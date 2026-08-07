defmodule Sheetwork.PdfWorker do
  @moduledoc """
  Two-layer PDF cache: browser (ETag) → ETS → NIF render.

  Postgres is write-through on every render and read at startup (load_db_cache/0)
  to pre-warm ETS, avoiding NIF renders after a restart.

  Renders are serialized through this GenServer to prevent concurrent NIF calls
  from loading font data multiple times.

  ETS reads happen *outside* the GenServer — fully concurrent, zero bottleneck
  for already-cached worksheets.

  Cache key format:
  - Weekly PDFs: `{"weekly", user_id, name}` where name = "week-YYYY-MM-DD"
  - Other PDFs:  `{category, name}` (unchanged)
  """
  use GenServer
  require Logger

  import Ecto.Query
  alias Sheetwork.Repo
  alias Sheetwork.Schema.Week
  alias SheetworkWeb.WeekSerializer

  @topic "worksheets:changed"
  @call_timeout 120_000
  @table :pdf_cache

  # ── Public API ────────────────────────────────────────────────────────────────

  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @doc """
  Returns `{pdf, etag}` for a user-owned weekly PDF, or `nil` on cache miss.
  """
  def cached("weekly", user_id, name) when is_integer(user_id) do
    case :ets.lookup(@table, {"weekly", user_id, name}) do
      [{_, pdf, etag}] -> {pdf, etag}
      [] -> nil
    end
  end

  @doc """
  Returns `{pdf, etag}` for a non-user PDF, or `nil` on cache miss.
  """
  def cached(category, name) do
    case :ets.lookup(@table, {category, name}) do
      [{_, pdf, etag}] -> {pdf, etag}
      [] -> nil
    end
  end

  @doc """
  Returns `{pdf, etag}` for a user-owned weekly PDF.
  Hits the GenServer only on ETS miss (NIF render).
  """
  def render("weekly", user_id, name, doc) when is_integer(user_id) do
    case :ets.lookup(@table, {"weekly", user_id, name}) do
      [{_, pdf, etag}] -> {pdf, etag}
      [] -> GenServer.call(__MODULE__, {:render, "weekly", user_id, name, doc}, @call_timeout)
    end
  end

  @doc """
  Returns `{pdf, etag}` for a non-user PDF.
  """
  def render(category, name, doc) do
    case :ets.lookup(@table, {category, name}) do
      [{_, pdf, etag}] -> {pdf, etag}
      [] -> GenServer.call(__MODULE__, {:render, category, nil, name, doc}, @call_timeout)
    end
  end

  @doc """
  Clears the entire ETS cache and wipes all cached PDFs from Postgres.
  """
  def clear_cache do
    :ets.delete_all_objects(@table)
    Repo.update_all(Week, set: [pdf_bytes: nil, pdf_cached_at: nil])
    :ok
  end

  @doc """
  Invalidates the weekly PDF cache for a specific user (ETS + Postgres).
  """
  def invalidate_weekly_cache(user_id) when is_integer(user_id) do
    :ets.match_delete(@table, {{"weekly", user_id, :_}, :_, :_})
    Repo.update_all(from(w in Week, where: w.user_id == ^user_id), set: [pdf_bytes: nil, pdf_cached_at: nil])
    :ok
  end

  @doc """
  Clears the weekly PDF cache for a user, pre-renders all currently-cached weeks,
  then broadcasts `"pdf:invalidated"` so clients refresh only after PDFs are ready.
  Runs inside the GenServer to serialize with normal renders.
  """
  def rerender_and_notify(user_id) when is_integer(user_id) do
    GenServer.cast(__MODULE__, {:rerender_and_notify, user_id})
  end

  @doc """
  Load all Postgres-cached PDFs into ETS. Called once at startup by the
  prewarm task — fast path that avoids NIF renders for already-cached weeks.
  """
  def load_db_cache do
    Repo.all(
      from w in Week,
        where: not is_nil(w.pdf_bytes),
        select: {w.user_id, w.start_date, w.pdf_bytes, w.pdf_cached_at}
    )
    |> Enum.each(fn {user_id, start_date, pdf_bytes, pdf_cached_at} ->
      name = "week-#{start_date}"
      :ets.insert(@table, {{"weekly", user_id, name}, pdf_bytes, make_etag(pdf_cached_at)})
    end)
  end

  # ── GenServer ─────────────────────────────────────────────────────────────────

  @impl true
  def init(_) do
    :ets.new(@table, [:named_table, :public, read_concurrency: true])
    Phoenix.PubSub.subscribe(Sheetwork.PubSub, @topic)
    try do
      load_db_cache()
    rescue
      _ -> :ok
    end

    Task.start(fn -> Sheetwork.Pdf.render_hello() end)

    {:ok, nil}
  end

  @impl true
  def handle_call({:render, "weekly", user_id, name, doc}, _from, state) when is_integer(user_id) do
    ets_key = {"weekly", user_id, name}
    result =
      case :ets.lookup(@table, ets_key) do
        [{_, pdf, etag}] ->
          {pdf, etag}

        [] ->
          pdf = Sheetwork.Pdf.render(doc)
          if is_binary(pdf) do
            etag = persist_to_db("weekly", user_id, name, pdf)
            :ets.insert(@table, {ets_key, pdf, etag})
            {pdf, etag}
          else
            Logger.error("[PdfWorker] render failed: #{inspect(pdf)}")
            {pdf, nil}
          end
      end

    {:reply, result, state}
  end

  @impl true
  def handle_call({:render, category, nil, name, doc}, _from, state) do
    ets_key = {category, name}
    result =
      case :ets.lookup(@table, ets_key) do
        [{_, pdf, etag}] ->
          {pdf, etag}

        [] ->
          pdf = Sheetwork.Pdf.render(doc)
          if is_binary(pdf) do
            etag = nil
            :ets.insert(@table, {ets_key, pdf, etag})
            {pdf, etag}
          else
            Logger.error("[PdfWorker] render failed: #{inspect(pdf)}")
            {pdf, nil}
          end
      end

    {:reply, result, state}
  end

  @impl true
  def handle_cast({:rerender_and_notify, user_id}, state) do
    cached_names =
      :ets.match(@table, {{"weekly", user_id, :"$1"}, :_, :_})
      |> List.flatten()

    :ets.match_delete(@table, {{"weekly", user_id, :_}, :_, :_})
    Repo.update_all(from(w in Week, where: w.user_id == ^user_id), set: [pdf_bytes: nil, pdf_cached_at: nil])

    for name <- cached_names do
      with [_, date_str] <- Regex.run(~r/week-(\d{4}-\d{2}-\d{2})/, name),
           {:ok, date} <- Date.from_iso8601(date_str),
           %Week{id: week_id} <- Repo.one(from w in Week, where: w.start_date == ^date and w.user_id == ^user_id) do
        week = WeekSerializer.load_week_by_id(week_id)
        doc = Sheetwork.Doc.WeeklyLoader.from_week(week)
        pdf = Sheetwork.Pdf.render(doc)

        if is_binary(pdf) do
          etag = persist_to_db("weekly", user_id, name, pdf)
          :ets.insert(@table, {{"weekly", user_id, name}, pdf, etag})
        end
      end
    end

    Phoenix.PubSub.broadcast(Sheetwork.PubSub, "pdf:invalidated", %{path: "template"})
    {:noreply, state}
  end

  @impl true
  def handle_info(%{path: path}, state) do
    :ets.delete_all_objects(@table)
    unless String.ends_with?(path, ".yml") do
      Phoenix.PubSub.broadcast(Sheetwork.PubSub, "pdf:invalidated", %{path: path})
    end
    {:noreply, state}
  end

  # ── Postgres helpers ──────────────────────────────────────────────────────────

  defp persist_to_db("weekly", user_id, name, pdf) when is_integer(user_id) do
    with [_, date_str] <- Regex.run(~r/week-(\d{4}-\d{2}-\d{2})/, name),
         {:ok, date} <- Date.from_iso8601(date_str) do
      now = DateTime.utc_now() |> DateTime.truncate(:second)

      Repo.update_all(
        from(w in Week, where: w.start_date == ^date and w.user_id == ^user_id),
        set: [pdf_bytes: pdf, pdf_cached_at: now, updated_at: now]
      )

      make_etag(now)
    else
      _ -> nil
    end
  end

  defp persist_to_db(_, _, _, _), do: nil

  defp make_etag(nil), do: nil
  defp make_etag(%DateTime{} = dt), do: "\"#{DateTime.to_unix(dt)}\""
end
