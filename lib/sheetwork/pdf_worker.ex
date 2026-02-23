defmodule Sheetwork.PdfWorker do
  @moduledoc """
  Three-layer PDF cache: browser (ETag) → in-memory (ETS) → Postgres → NIF render.

  Renders are serialized through this GenServer to prevent concurrent NIF calls
  from loading font data multiple times.

  ETS reads happen *outside* the GenServer — fully concurrent, zero bottleneck
  for already-cached worksheets.
  """
  use GenServer

  import Ecto.Query
  alias Sheetwork.Repo
  alias Sheetwork.Schema.Week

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
  Returns `{pdf, etag}`. Hits the GenServer only on ETS miss (Postgres check
  or NIF render). `doc` is only evaluated if a render is actually needed.
  """
  def render(category, name, doc) do
    case :ets.lookup(@table, {category, name}) do
      [{_, pdf, etag}] -> {pdf, etag}
      [] -> GenServer.call(__MODULE__, {:render, category, name, doc}, @call_timeout)
    end
  end

  @doc """
  Load all Postgres-cached PDFs into ETS. Called once at startup by the
  prewarm task — fast path that avoids NIF renders for already-cached weeks.
  """
  def load_db_cache do
    Repo.all(
      from w in Week,
        where: not is_nil(w.pdf_bytes),
        select: {w.start_date, w.pdf_bytes, w.pdf_cached_at}
    )
    |> Enum.each(fn {start_date, pdf_bytes, pdf_cached_at} ->
      name = "week-#{start_date}"
      :ets.insert(@table, {{"weekly", name}, pdf_bytes, make_etag(pdf_cached_at)})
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
          case load_from_db(category, name) do
            {:ok, pdf, etag} ->
              :ets.insert(@table, {{category, name}, pdf, etag})
              {pdf, etag}

            :miss ->
              pdf = Sheetwork.Pdf.render(doc)
              etag = persist_to_db(category, name, pdf)
              :ets.insert(@table, {{category, name}, pdf, etag})
              {pdf, etag}
          end
      end

    {:reply, result, state}
  end

  @impl true
  def handle_info(%{path: _}, state) do
    # Clear only ETS — Postgres keeps the last rendered PDF so the next
    # restart can load it instantly. The next request after a file change
    # will re-render and update Postgres with the fresh content.
    :ets.delete_all_objects(@table)
    {:noreply, state}
  end

  # ── Postgres helpers ──────────────────────────────────────────────────────────

  defp load_from_db("weekly", name) do
    with [_, date_str] <- Regex.run(~r/week-(\d{4}-\d{2}-\d{2})/, name),
         {:ok, date} <- Date.from_iso8601(date_str),
         %Week{pdf_bytes: bytes, pdf_cached_at: cached_at} when is_binary(bytes) <-
           Repo.get_by(Week, start_date: date) do
      {:ok, bytes, make_etag(cached_at)}
    else
      _ -> :miss
    end
  end

  defp load_from_db(_, _), do: :miss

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

  defp make_etag(nil), do: nil
  defp make_etag(%DateTime{} = dt), do: "\"#{DateTime.to_unix(dt)}\""
end
