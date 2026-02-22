defmodule Sheetwork.PdfWorker do
  @moduledoc """
  Serializes PDF renders and caches results in memory.

  Because each Typst render loads the full font set into memory, concurrent
  NIF calls can OOM-kill the VM. This GenServer ensures at most one render
  runs at a time. Cached PDFs are returned immediately on repeat requests.

  The entire cache is cleared on any `"worksheets:changed"` PubSub event
  so stale PDFs are never served after a file edit.
  """
  use GenServer

  @topic "worksheets:changed"
  @call_timeout 120_000

  def start_link(_), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)

  @doc "Render `{category, name}` to PDF bytes, using the cache when available."
  def render(category, name, doc) do
    GenServer.call(__MODULE__, {:render, category, name, doc}, @call_timeout)
  end

  @impl true
  def init(_) do
    Phoenix.PubSub.subscribe(Sheetwork.PubSub, @topic)
    {:ok, %{}}
  end

  @impl true
  def handle_call({:render, category, name, doc}, _from, cache) do
    key = {category, name}

    case Map.get(cache, key) do
      nil ->
        pdf = Sheetwork.Pdf.render(doc)
        {:reply, pdf, Map.put(cache, key, pdf)}

      pdf ->
        {:reply, pdf, cache}
    end
  end

  @impl true
  def handle_info(%{path: _}, _cache) do
    # Any file change → drop the whole cache so next render is fresh.
    {:noreply, %{}}
  end
end
