defmodule SheetworkWeb.FileWatcherChannel do
  @moduledoc "Phoenix channel that relays PDF-invalidation and week-import events to connected browser clients."

  use SheetworkWeb, :channel

  @impl true
  def join("file_watcher:updates", _params, socket) do
    Phoenix.PubSub.subscribe(Sheetwork.PubSub, "pdf:invalidated")
    Phoenix.PubSub.subscribe(Sheetwork.PubSub, "weeks:imported")
    {:ok, socket}
  end

  @impl true
  def handle_info(%{path: _path}, socket) do
    push(socket, "changed", %{})
    {:noreply, socket}
  end

  def handle_info({:imported, start_date}, socket) do
    push(socket, "imported", %{start_date: start_date})
    {:noreply, socket}
  end

  def handle_info(_msg, socket), do: {:noreply, socket}
end
