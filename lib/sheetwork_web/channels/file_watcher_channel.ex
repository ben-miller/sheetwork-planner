defmodule SheetworkWeb.FileWatcherChannel do
  use SheetworkWeb, :channel

  @impl true
  def join("file_watcher:updates", _params, socket) do
    Phoenix.PubSub.subscribe(Sheetwork.PubSub, "worksheets:changed")
    {:ok, socket}
  end

  @impl true
  def handle_info(%{path: _path}, socket) do
    push(socket, "changed", %{})
    {:noreply, socket}
  end

  def handle_info(_msg, socket), do: {:noreply, socket}
end
