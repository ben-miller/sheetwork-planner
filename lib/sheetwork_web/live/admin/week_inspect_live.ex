defmodule SheetworkWeb.Admin.WeekInspectLive do
  use SheetworkWeb, :live_view

  alias Sheetwork.Repo
  alias Sheetwork.Schema.{Week, ChecklistItem}

  @topic "weeks:imported"

  @impl true
  def mount(%{"start_date" => start_date_str}, _session, socket) do
    start_date = Date.from_iso8601!(start_date_str)
    if connected?(socket), do: Phoenix.PubSub.subscribe(Sheetwork.PubSub, @topic)
    week = load_week(start_date)
    days = Enum.sort_by(week.days, & &1.date)
    {:ok, assign(socket,
      week: week,
      days: days,
      start_date: start_date,
      resolved: true,
      page_title: "Week #{start_date}"
    )}
  end

  @impl true
  def handle_info({:imported, start_date}, %{assigns: %{start_date: start_date}} = socket) do
    week = load_week(start_date)
    days = Enum.sort_by(week.days, & &1.date)
    {:noreply, assign(socket, week: week, days: days)}
  end

  def handle_info(_, socket), do: {:noreply, socket}

  @impl true
  def handle_event("toggle_resolved", _, socket) do
    {:noreply, assign(socket, resolved: not socket.assigns.resolved)}
  end

  defp load_week(start_date) do
    Repo.get_by!(Week, start_date: start_date)
    |> Repo.preload([
      :quote,
      reflection_prompts: [:only_tags, :except_tags],
      days: [
        :tags,
        insertions: :insertion_items,
        schedule: [
          routines: [
            :only_tags,
            :except_tags,
            sections: [
              checklist_items: [:only_tags, :except_tags, children: [:only_tags, :except_tags]],
              hints: [:only_tags, :except_tags]
            ]
          ]
        ]
      ]
    ])
  end

  # ── Tag-based schedule resolution ─────────────────────────────────────────────

  # Returns a DailySchedule with:
  #   - Core Habits and Reflection routines excluded
  #   - Remaining routines filtered by their own only/except tags
  #   - Checklist items within each routine filtered by item-level tags
  #   - Insert items expanded inline using day.insertions
  #   - Hints filtered by item-level tags
  defp resolve_schedule(day) do
    day_tag_names = MapSet.new(day.tags, & &1.name)

    routines =
      day.schedule.routines
      |> Enum.reject(&(&1.name in ["Core Habits", "Reflection"]))
      |> Enum.filter(&matches_tags?(&1, day_tag_names))
      |> Enum.map(fn routine ->
        sections = Enum.map(routine.sections, fn section ->
          items =
            section.checklist_items
            |> Enum.filter(&matches_tags?(&1, day_tag_names))
            |> Enum.flat_map(&expand_item(&1, day.insertions))

          hints = Enum.filter(section.hints, &matches_tags?(&1, day_tag_names))

          %{section | checklist_items: items, hints: hints}
        end)

        %{routine | sections: sections}
      end)

    %{day.schedule | routines: routines}
  end

  defp matches_tags?(item, day_tag_names) do
    only_names = Enum.map(item.only_tags, & &1.name)
    except_names = Enum.map(item.except_tags, & &1.name)

    pass_only =
      if only_names == [],
        do: true,
        else: Enum.any?(only_names, &MapSet.member?(day_tag_names, &1))

    pass_except =
      if except_names == [],
        do: true,
        else: not Enum.any?(except_names, &MapSet.member?(day_tag_names, &1))

    pass_only and pass_except
  end

  defp expand_item(%ChecklistItem{type: :insert} = item, insertions) do
    case Enum.find(insertions, &(&1.name == item.slot_name)) do
      nil ->
        []

      ins ->
        items =
          Enum.map(ins.insertion_items, fn ii ->
            %ChecklistItem{
              type: :item,
              position: ii.position,
              text: ii.text,
              important: item.important or ii.important,
              only_tags: [],
              except_tags: [],
              children: []
            }
          end)

        if ins.display_name && items != [] do
          [%ChecklistItem{
            type: :sub_checklist,
            position: item.position,
            text: ins.display_name,
            important: item.important,
            only_tags: [],
            except_tags: [],
            children: items
          }]
        else
          items
        end
    end
  end

  defp expand_item(%ChecklistItem{type: :sub_checklist} = item, insertions) do
    expanded = Enum.flat_map(item.children, &expand_item(&1, insertions))
    [%{item | children: expanded}]
  end

  defp expand_item(%ChecklistItem{type: type} = item, _insertions)
       when type in [:item, :separator], do: [item]

  defp expand_item(item, _insertions), do: [item]

  # ── Render ────────────────────────────────────────────────────────────────────

  @impl true
  def render(assigns) do
    ~H"""
    <div class="flex h-screen overflow-hidden">
      <.admin_sidebar current_url={@current_url} />
      <main class="flex-1 overflow-y-auto p-6">
        <SheetworkWeb.Layouts.flash_group flash={@flash} />
        <div class="max-w-3xl">
          <div class="flex items-center gap-3 mb-5">
            <.link navigate={~p"/admin/inspect"} class="text-sm text-base-content/50 hover:text-base-content">
              ← Weeks
            </.link>
            <h1 class="text-xl font-semibold flex-1">
              Week of <%= @week.start_date %> – <%= @week.end_date %>
            </h1>
            <button
              phx-click="toggle_resolved"
              class={[
                "btn btn-xs",
                if(@resolved, do: "btn-primary", else: "btn-ghost border border-base-300")
              ]}
            >
              <%= if @resolved, do: "Resolved", else: "Raw" %>
            </button>
            <.link
              href={~p"/worksheets/weekly/week-#{Date.to_iso8601(@week.start_date)}/view"}
              target="_blank"
              class="text-sm text-primary underline"
            >
              View PDF ↗
            </.link>
          </div>

          <blockquote
            :if={@week.quote}
            class="mb-5 border-l-2 border-base-300 pl-4 text-sm italic text-base-content/60"
          >
            "<%= @week.quote.text %>"
            <cite :if={@week.quote.author} class="block mt-0.5 not-italic">
              — <%= @week.quote.author %>
            </cite>
          </blockquote>

          <div class="space-y-2">
            <details :for={day <- @days} class="border border-base-300 rounded" open>
              <summary class="cursor-pointer select-none list-none flex items-center gap-2 px-4 py-2 bg-base-200 rounded-t">
                <span class="font-semibold text-sm w-20 shrink-0"><%= day_label(day.date) %></span>
                <div class="flex flex-wrap gap-1">
                  <span
                    :for={tag <- Enum.sort_by(day.tags, & &1.name)}
                    class="badge badge-sm badge-ghost font-mono"
                  >
                    <%= tag.name %>
                  </span>
                </div>
              </summary>
              <div class="px-4 py-3 space-y-4 text-sm">
                <.day_insertions insertions={day.insertions} />
                <.day_routines schedule={if @resolved, do: resolve_schedule(day), else: day.schedule} />
              </div>
            </details>
          </div>
        </div>
      </main>
    </div>
    """
  end

  # ── Day components ────────────────────────────────────────────────────────────

  defp day_insertions(%{insertions: []} = assigns), do: ~H""

  defp day_insertions(assigns) do
    ~H"""
    <div>
      <h3 class="text-xs font-bold uppercase tracking-wider text-base-content/40 mb-1.5">
        Insertions
      </h3>
      <div class="space-y-2">
        <div :for={ins <- @insertions}>
          <span class="font-mono font-semibold"><%= ins.name %></span>
          <span :if={ins.display_name} class="text-base-content/50 ml-1">
            "<%= ins.display_name %>"
          </span>
          <ul class="ml-4 mt-0.5 space-y-0.5">
            <li
              :for={item <- Enum.sort_by(ins.insertion_items, & &1.position)}
              class="flex items-center gap-1"
            >
              <span class="text-base-content/30">·</span>
              <span class={if item.important, do: "font-semibold"}><%= item.text %></span>
            </li>
          </ul>
        </div>
      </div>
    </div>
    """
  end

  defp day_routines(%{schedule: nil} = assigns), do: ~H""
  defp day_routines(%{schedule: %Ecto.Association.NotLoaded{}} = assigns), do: ~H""

  defp day_routines(assigns) do
    ~H"""
    <div>
      <h3 class="text-xs font-bold uppercase tracking-wider text-base-content/40 mb-1.5">
        Routines
      </h3>
      <div class="space-y-3">
        <div :for={routine <- Enum.sort_by(@schedule.routines, & &1.position)}>
          <div class="flex items-center gap-1.5 mb-1">
            <span class="font-semibold"><%= routine.name %></span>
            <span :for={t <- routine.only_tags} class="badge badge-xs badge-info">
              only:<%= t.name %>
            </span>
            <span :for={t <- routine.except_tags} class="badge badge-xs badge-warning">
              except:<%= t.name %>
            </span>
          </div>
          <div class="ml-4 space-y-2">
            <.render_section
              :for={section <- Enum.sort_by(routine.sections, & &1.position)}
              section={section}
            />
          </div>
        </div>
      </div>
    </div>
    """
  end

  defp render_section(assigns) do
    ~H"""
    <div>
      <div :if={@section.name} class="text-xs text-base-content/40 italic mb-0.5">
        <%= @section.name %>
      </div>
      <ul :if={@section.type == :checklist} class="space-y-0.5">
        <.render_item
          :for={item <- Enum.sort_by(@section.checklist_items, & &1.position)}
          item={item}
        />
      </ul>
      <ul :if={@section.type == :hint} class="space-y-0.5">
        <li :for={hint <- Enum.sort_by(@section.hints, & &1.position)} class="flex items-start gap-1">
          <span class="text-base-content/30 shrink-0">?</span>
          <span><%= hint.text %></span>
          <.tag_badges only={hint.only_tags} except={hint.except_tags} />
        </li>
      </ul>
    </div>
    """
  end

  defp render_item(%{item: %ChecklistItem{type: :separator}} = assigns) do
    ~H"""
    <li class="flex items-center gap-2 py-0.5">
      <div class="flex-1 border-t border-base-300" />
      <span :if={@item.text} class="text-xs text-base-content/40 italic shrink-0"><%= @item.text %></span>
      <div :if={@item.text} class="flex-1 border-t border-base-300" />
    </li>
    """
  end

  defp render_item(assigns) do
    ~H"""
    <li class="flex items-start gap-1">
      <span class="text-base-content/30 shrink-0 mt-px"><%= item_prefix(@item.type) %></span>
      <div>
        <span class={if @item.important, do: "font-semibold"}>
          <span :if={@item.type == :insert} class="font-mono text-primary">
            insert:<%= @item.slot_name %>
          </span>
          <span :if={@item.type != :insert}><%= @item.text %></span>
        </span>
        <.tag_badges only={@item.only_tags} except={@item.except_tags} />
        <ul :if={@item.children != []} class="ml-4 mt-0.5 space-y-0.5">
          <.render_item
            :for={child <- Enum.sort_by(@item.children, & &1.position)}
            item={child}
          />
        </ul>
      </div>
    </li>
    """
  end

  defp tag_badges(assigns) do
    ~H"""
    <span class="inline-flex gap-1 ml-1">
      <span :for={t <- @only} class="badge badge-xs badge-info">only:<%= t.name %></span>
      <span :for={t <- @except} class="badge badge-xs badge-warning">except:<%= t.name %></span>
    </span>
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

  defp day_label(date) do
    days = ~w[Mon Tue Wed Thu Fri Sat Sun]
    "#{Enum.at(days, Date.day_of_week(date) - 1)} #{date}"
  end

  defp item_prefix(:insert), do: "→"
  defp item_prefix(_), do: "·"
end
