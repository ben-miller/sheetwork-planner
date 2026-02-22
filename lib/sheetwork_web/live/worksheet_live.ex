defmodule SheetworkWeb.WorksheetLive do
  use SheetworkWeb, :live_view

  @topic "worksheets:changed"

  @impl true
  def mount(%{"category" => category, "name" => name}, _session, socket) do
    if connected?(socket), do: Phoenix.PubSub.subscribe(Sheetwork.PubSub, @topic)
    {:ok, assign(socket, category: category, name: name, t: System.system_time(:millisecond))}
  end

  @impl true
  def handle_event("reload", _params, socket) do
    {:noreply, assign(socket, t: System.system_time(:millisecond))}
  end

  @impl true
  def handle_info(%{path: _path}, socket) do
    {:noreply, assign(socket, t: System.system_time(:millisecond))}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <button
      phx-click="reload"
      style="position:fixed;top:8px;right:8px;z-index:9999;padding:4px 10px;font-size:12px;cursor:pointer;"
    >
      Reload
    </button>
    <iframe
      src={~p"/worksheets/#{@category}/#{@name}?t=#{@t}"}
      style="position:fixed;top:0;left:0;width:100%;height:100%;border:none;"
    ></iframe>
    """
  end
end
