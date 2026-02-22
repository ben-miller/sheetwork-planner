defmodule SheetworkWeb.WorksheetIndexLive do
  use SheetworkWeb, :live_view

  @topic "worksheets:changed"
  @layout Application.compile_env(:sheetwork, :worksheet_index_layout, :sidebar)

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Phoenix.PubSub.subscribe(Sheetwork.PubSub, @topic)

    ws = Application.fetch_env!(:sheetwork, :worksheets_path)
    worksheets_dir = Path.join(ws, "worksheets")

    groups =
      File.ls!(worksheets_dir)
      |> Enum.filter(&File.dir?(Path.join(worksheets_dir, &1)))
      |> Enum.sort()
      |> Enum.map(fn category ->
        names =
          File.ls!(Path.join(worksheets_dir, category))
          |> Enum.filter(&String.ends_with?(&1, ".yml"))
          |> Enum.map(&String.replace_suffix(&1, ".yml", ""))
          |> Enum.sort(:desc)

        {category, names}
      end)
      |> Enum.reject(fn {_, names} -> names == [] end)

    {:ok, assign(socket, groups: groups, selected: nil, t: System.system_time(:millisecond))}
  end

  @impl true
  def handle_event("select", %{"category" => cat, "name" => nm}, socket) do
    {:noreply, assign(socket, selected: {cat, nm}, t: System.system_time(:millisecond))}
  end

  @impl true
  def handle_info(%{path: _path}, socket) do
    {:noreply, assign(socket, t: System.system_time(:millisecond))}
  end

  @impl true
  def render(assigns) do
    case @layout do
      :grid -> render_grid(assigns)
      _ -> render_sidebar(assigns)
    end
  end

  defp render_sidebar(assigns) do
    ~H"""
    <div class="flex h-[calc(100vh-4rem)] overflow-hidden">
      <div class="w-64 shrink-0 overflow-y-auto border-r border-base-300 bg-base-200 p-2">
        <%= for {category, names} <- @groups do %>
          <details open>
            <summary class="cursor-pointer select-none rounded px-2 py-1 font-semibold hover:bg-base-300 capitalize flex justify-between list-none">
              <%= category %>
              <span class="text-xs opacity-50"><%= length(names) %></span>
            </summary>
            <ul class="mt-1 mb-2 space-y-0.5">
              <%= for name <- names do %>
                <% active = @selected == {category, name} %>
                <li>
                  <button
                    phx-click="select"
                    phx-value-category={category}
                    phx-value-name={name}
                    class={"w-full text-left rounded px-3 py-1 text-sm truncate " <>
                           if(active, do: "bg-primary text-primary-content",
                                      else: "hover:bg-base-300")}
                  >
                    <%= name %>
                  </button>
                </li>
              <% end %>
            </ul>
          </details>
        <% end %>
      </div>
      <%= render_preview(assigns) %>
    </div>
    """
  end

  defp render_grid(assigns) do
    ~H"""
    <div class="flex h-[calc(100vh-4rem)] overflow-hidden">
      <div class="w-80 shrink-0 overflow-y-auto border-r border-base-300 bg-base-200 p-3 space-y-4">
        <%= for {category, names} <- @groups do %>
          <section>
            <h3 class="text-xs font-bold uppercase tracking-wider text-base-content/50 mb-2 px-1 capitalize">
              <%= category %>
            </h3>
            <div class="flex flex-wrap gap-1.5">
              <%= for name <- names do %>
                <% active = @selected == {category, name} %>
                <button
                  phx-click="select"
                  phx-value-category={category}
                  phx-value-name={name}
                  class={"rounded px-2.5 py-1 text-xs " <>
                         if(active, do: "bg-primary text-primary-content",
                                    else: "bg-base-300 hover:bg-base-content/20")}
                >
                  <%= name %>
                </button>
              <% end %>
            </div>
          </section>
        <% end %>
      </div>
      <%= render_preview(assigns) %>
    </div>
    """
  end

  defp render_preview(assigns) do
    ~H"""
    <div class="flex-1 flex flex-col overflow-hidden bg-base-100">
      <%= if @selected do %>
        <% {cat, nm} = @selected %>
        <div class="shrink-0 flex items-center justify-between px-3 py-1 border-b border-base-300 bg-base-200 text-sm">
          <span class="text-base-content/60 truncate"><%= cat %> / <%= nm %></span>
          <a href={~p"/worksheets/#{cat}/#{nm}"} target="_blank"
             class="ml-3 shrink-0 text-xs text-base-content/50 hover:text-base-content underline underline-offset-2">
            Print PDF
          </a>
        </div>
        <iframe src={~p"/worksheets/#{cat}/#{nm}?t=#{@t}"}
                class="flex-1 border-none"></iframe>
      <% else %>
        <div class="flex h-full items-center justify-center text-base-content/40 text-sm">
          Select a worksheet
        </div>
      <% end %>
    </div>
    """
  end
end
