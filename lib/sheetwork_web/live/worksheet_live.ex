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
    <style>
      @media print { .no-print { display: none !important; } }
    </style>
    <div class="no-print" style="position:fixed;top:8px;right:8px;z-index:9999;display:flex;gap:6px;align-items:center;">
      <.link navigate={~p"/worksheets"} style="padding:4px 10px;font-size:12px;background:#e5e7eb;border-radius:3px;color:#374151;text-decoration:none;">
        ← All
      </.link>
      <a href={~p"/worksheets/#{@category}/#{@name}"} target="_blank" style="padding:4px 10px;font-size:12px;background:#e5e7eb;border-radius:3px;color:#374151;text-decoration:none;">
        Print PDF
      </a>
      <button
        phx-click="reload"
        style="padding:4px 10px;font-size:12px;cursor:pointer;background:#e5e7eb;border:none;border-radius:3px;"
      >
        Reload
      </button>
    </div>
    <iframe
      src={~p"/worksheets/#{@category}/#{@name}?t=#{@t}"}
      style="position:fixed;top:0;left:0;width:100%;height:100%;border:none;"
    ></iframe>
    """
  end
end
