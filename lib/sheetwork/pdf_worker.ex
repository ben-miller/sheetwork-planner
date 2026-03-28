defmodule Sheetwork.PdfWorker do
  @moduledoc """
  Two-layer PDF cache: browser (ETag) → ETS → NIF render.

  Postgres is write-through on every render and read at startup (load_db_cache/0)
  to pre-warm ETS, avoiding NIF renders after a restart.

  Renders are serialized through this GenServer to prevent concurrent NIF calls
  from loading font data multiple times.

  ETS reads happen *outside* the GenServer — fully concurrent, zero bottleneck
  for already-cached worksheets.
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
  Returns `{pdf, etag}` if the PDF is in the ETS cache, else `nil`.
  Never touches the GenServer — safe to call from any process concurrently.
  """
  def cached(category, name) do
    case :ets.lookup(@table, {category, name}) do
      [{_, pdf, etag}] -> {pdf, etag}
      [] -> nil
    end
  end

  @doc """
  Returns `{pdf, etag}`. Hits the GenServer only on ETS miss (NIF render).
  `doc` is only evaluated if a render is actually needed.
  """
  def render(category, name, doc) do
    case :ets.lookup(@table, {category, name}) do
      [{_, pdf, etag}] -> {pdf, etag}
      [] -> GenServer.call(__MODULE__, {:render, category, name, doc}, @call_timeout)
    end
  end

  @doc """
  Clears the ETS cache and wipes all cached PDFs from Postgres.
  Useful in development after Elixir code changes affect rendering output.

      mix run -e "Sheetwork.PdfWorker.clear_cache()"
  """
  def clear_cache do
    :ets.delete_all_objects(@table)

    Repo.update_all(Week, set: [pdf_bytes: nil, pdf_cached_at: nil])
    :ok
  end

  @doc """
  Invalidates only the weekly PDF cache (ETS + Postgres).
  Call after changes to slot tracks or other data that affects week PDFs
  but not worksheet files.
  """
  def invalidate_weekly_cache do
    :ets.match_delete(@table, {{"weekly", :_}, :_, :_})
    Repo.update_all(Week, set: [pdf_bytes: nil, pdf_cached_at: nil])
    :ok
  end

  @doc """
  Clears the weekly PDF cache, pre-renders all currently-cached weeks, then
  broadcasts `"pdf:invalidated"` so clients refresh only after PDFs are ready.
  Runs inside the GenServer to serialize with normal renders.
  """
  def rerender_and_notify do
    GenServer.cast(__MODULE__, :rerender_and_notify)
  end

  @doc """
  Load all Postgres-cached PDFs into ETS. Called once at startup by the
  prewarm task — fast path that avoids NIF renders for already-cached weeks.
  """
  def load_db_cache do
    ws = Application.get_env(:sheetwork, :worksheets_path)

    Repo.all(
      from w in Week,
        where: not is_nil(w.pdf_bytes),
        select: {w.start_date, w.pdf_bytes, w.pdf_cached_at}
    )
    |> Enum.each(fn {start_date, pdf_bytes, pdf_cached_at} ->
      name = "week-#{start_date}"
      path = Path.join([ws, "worksheets", "weekly", "#{name}.yml"])

      if file_cached?(path, pdf_cached_at) do
        :ets.insert(@table, {{"weekly", name}, pdf_bytes, make_etag(pdf_cached_at)})
      end
    end)
  end

  # ── GenServer ─────────────────────────────────────────────────────────────────

  @impl true
  def init(_) do
    :ets.new(@table, [:named_table, :public, read_concurrency: true])
    Phoenix.PubSub.subscribe(Sheetwork.PubSub, @topic)
    # Synchronous — PdfWorker is before SheetworkWeb.Endpoint in the supervision
    # tree, so ETS is fully populated before the first HTTP request can arrive.
    # Rescued so test environments (no sandbox connection) start cleanly.
    try do
      load_db_cache()
    rescue
      _ -> :ok
    end

    # Warm the NIF font cache in the background so the first real render is fast.
    # render_hello() is a no-op from a caching perspective — result is discarded.
    Task.start(fn -> Sheetwork.Pdf.render_hello() end)

    {:ok, nil}
  end

  @impl true
  def handle_call({:render, category, name, doc}, _from, state) do
    result =
      case :ets.lookup(@table, {category, name}) do
        [{_, pdf, etag}] ->
          {pdf, etag}

        [] ->
          pdf = Sheetwork.Pdf.render(doc)
          if is_binary(pdf) do
            etag = persist_to_db(category, name, pdf)
            :ets.insert(@table, {{category, name}, pdf, etag})
            {pdf, etag}
          else
            Logger.error("[PdfWorker] render failed: #{inspect(pdf)}")
            {pdf, nil}
          end
      end

    {:reply, result, state}
  end

  @impl true
  def handle_cast(:rerender_and_notify, state) do
    # Capture which weeks are currently cached before clearing.
    cached_names =
      :ets.match(@table, {{"weekly", :"$1"}, :_, :_})
      |> List.flatten()

    :ets.match_delete(@table, {{"weekly", :_}, :_, :_})
    Repo.update_all(Week, set: [pdf_bytes: nil, pdf_cached_at: nil])

    # Re-render each previously-cached week so clients get an ETS hit on refresh.
    for name <- cached_names do
      with [_, date_str] <- Regex.run(~r/week-(\d{4}-\d{2}-\d{2})/, name),
           {:ok, date} <- Date.from_iso8601(date_str),
           %Week{id: week_id} <- Repo.one(from w in Week, where: w.start_date == ^date) do
        doc = week_id |> WeekSerializer.load_week_by_id() |> Sheetwork.Doc.Builder.from_week()
        pdf = Sheetwork.Pdf.render(doc)

        if is_binary(pdf) do
          etag = persist_to_db("weekly", name, pdf)
          :ets.insert(@table, {{"weekly", name}, pdf, etag})
        end
      end
    end

    Phoenix.PubSub.broadcast(Sheetwork.PubSub, "pdf:invalidated", %{path: "template"})
    {:noreply, state}
  end

  @impl true
  def handle_info(%{path: path}, state) do
    :ets.delete_all_objects(@table)
    # For .yml changes, ImportWatcher owns the "pdf:invalidated" broadcast
    # (after re-importing DB data). For other files (.typ, .ex), notify immediately.
    unless String.ends_with?(path, ".yml") do
      Phoenix.PubSub.broadcast(Sheetwork.PubSub, "pdf:invalidated", %{path: path})
    end
    {:noreply, state}
  end

  # ── Postgres helpers ──────────────────────────────────────────────────────────

  defp persist_to_db("weekly", name, pdf) do
    with [_, date_str] <- Regex.run(~r/week-(\d{4}-\d{2}-\d{2})/, name),
         {:ok, date} <- Date.from_iso8601(date_str) do
      now = DateTime.utc_now() |> DateTime.truncate(:second)

      Repo.update_all(
        from(w in Week, where: w.start_date == ^date),
        set: [pdf_bytes: pdf, pdf_cached_at: now, updated_at: now]
      )

      make_etag(now)
    else
      _ -> nil
    end
  end

  defp persist_to_db(_, _, _), do: nil

  # Returns true if the file hasn't been modified since the PDF was cached.
  defp file_cached?(path, %DateTime{} = cached_at) do
    case File.stat(path, time: :posix) do
      {:ok, %{mtime: mtime}} -> mtime <= DateTime.to_unix(cached_at)
      {:error, _} -> true  # no file means nothing can invalidate the cache
    end
  end

  defp file_cached?(_, _), do: false

  defp make_etag(nil), do: nil
  defp make_etag(%DateTime{} = dt), do: "\"#{DateTime.to_unix(dt)}\""
end
