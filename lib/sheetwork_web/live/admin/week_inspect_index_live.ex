defmodule SheetworkWeb.Admin.WeekInspectIndexLive do
  use SheetworkWeb, :live_view

  alias Sheetwork.Repo
  alias Sheetwork.Schema.Week
  import Ecto.Query

  @topic "weeks:imported"

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Phoenix.PubSub.subscribe(Sheetwork.PubSub, @topic)
    {:ok, assign(socket, weeks: load_weeks(), page_title: "Inspect")}
  end

  @impl true
  def handle_info({:imported, _}, socket) do
    {:noreply, assign(socket, weeks: load_weeks())}
  end

  def handle_info(_, socket), do: {:noreply, socket}

  defp load_weeks do
    Repo.all(from w in Week, order_by: [desc: w.start_date])
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="flex h-screen overflow-hidden">
      <.admin_sidebar current_url={@current_url} />
      <main class="flex-1 overflow-y-auto p-6">
        <SheetworkWeb.Layouts.flash_group flash={@flash} />
        <div class="max-w-xl">
          <h1 class="text-xl font-semibold mb-4">Imported Weeks</h1>
          <div class="space-y-1">
            <div
              :for={week <- @weeks}
              class="flex items-center gap-4 border border-base-300 rounded px-4 py-2 hover:bg-base-200"
            >
              <span class="font-mono text-sm flex-1 text-base-content/80">
                <%= week.start_date %> – <%= week.end_date %>
              </span>
              <.link navigate={~p"/admin/inspect/#{Date.to_iso8601(week.start_date)}"} class="text-sm text-primary underline">
                View
              </.link>
            </div>
            <p :if={@weeks == []} class="text-sm text-base-content/50">
              No weeks imported yet.
            </p>
          </div>
        </div>
      </main>
    </div>
    """
  end

  defp admin_sidebar(assigns) do
    ~H"""
    <nav class="w-56 shrink-0 bg-base-200 border-r border-base-300 overflow-y-auto p-2 space-y-0.5">
      <Backpex.HTML.Layout.sidebar_item current_url={@current_url} navigate={~p"/admin/weeks"}>
        <.icon name="hero-calendar" class="size-5" /> Weeks
      </Backpex.HTML.Layout.sidebar_item>
      <Backpex.HTML.Layout.sidebar_item current_url={@current_url} navigate={~p"/admin/quotes"}>
        <.icon name="hero-chat-bubble-left" class="size-5" /> Quotes
      </Backpex.HTML.Layout.sidebar_item>
      <Backpex.HTML.Layout.sidebar_item current_url={@current_url} navigate={~p"/admin/tags"}>
        <.icon name="hero-tag" class="size-5" /> Tags
      </Backpex.HTML.Layout.sidebar_item>
      <Backpex.HTML.Layout.sidebar_item current_url={@current_url} navigate={~p"/admin/days"}>
        <.icon name="hero-sun" class="size-5" /> Days
      </Backpex.HTML.Layout.sidebar_item>
      <Backpex.HTML.Layout.sidebar_item current_url={@current_url} navigate={~p"/admin/insertions"}>
        <.icon name="hero-arrow-down-on-square" class="size-5" /> Insertions
      </Backpex.HTML.Layout.sidebar_item>
      <div class="border-t border-base-300 my-1" />
      <Backpex.HTML.Layout.sidebar_item current_url={@current_url} navigate={~p"/admin/inspect"}>
        <.icon name="hero-magnifying-glass" class="size-5" /> Inspect
      </Backpex.HTML.Layout.sidebar_item>
    </nav>
    """
  end
end
