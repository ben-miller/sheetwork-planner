defmodule SheetworkWeb.Admin.WeekInspectLive do
  use SheetworkWeb, :live_view

  alias Sheetwork.Repo
  alias Sheetwork.Schema.{Week, ChecklistItem}
  alias Sheetwork.Doc.Builder

  @topic "weeks:imported"
  @changed_topic "worksheets:changed"

  @impl true
  def mount(%{"start_date" => start_date_str}, _session, socket) do
    start_date = Date.from_iso8601!(start_date_str)
    if connected?(socket) do
      Phoenix.PubSub.subscribe(Sheetwork.PubSub, @topic)
      Phoenix.PubSub.subscribe(Sheetwork.PubSub, @changed_topic)
    end
    week = load_week(start_date)
    days = Enum.sort_by(week.days, &Date.to_erl(&1.date))
    {:ok, assign(socket,
      week: week,
      days: days,
      start_date: start_date,
      resolved: true,
      show_routines: false,
      show_nav: false,
      t: System.system_time(:millisecond),
      page_title: "Week of " <> format_week_range(week.start_date, week.end_date)
    )}
  end

  @impl true
  def handle_info({:imported, start_date}, %{assigns: %{start_date: start_date}} = socket) do
    week = load_week(start_date)
    days = Enum.sort_by(week.days, &Date.to_erl(&1.date))
    {:noreply, assign(socket, week: week, days: days, t: System.system_time(:millisecond))}
  end

  def handle_info(%{path: _}, socket) do
    {:noreply, assign(socket, t: System.system_time(:millisecond))}
  end

  def handle_info(_, socket), do: {:noreply, socket}

  @impl true
  def handle_event("toggle_resolved", _, socket) do
    {:noreply, assign(socket, resolved: not socket.assigns.resolved)}
  end

  def handle_event("toggle_routines", _, socket) do
    {:noreply, assign(socket, show_routines: not socket.assigns.show_routines)}
  end

  def handle_event("toggle_nav", _, socket) do
    {:noreply, assign(socket, show_nav: not socket.assigns.show_nav)}
  end

  defp load_week(start_date) do
    Repo.get_by!(Week, start_date: start_date)
    |> Repo.preload([
      :quote,
      week_slots: :items,
      reflection_prompts: [:only_tags, :except_tags],
      days: [
        :tags,
        insertions: [insertion_items: :children],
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
              appointment: ii.appointment,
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

  defp collect_resolved_items(days, predicate) do
    Enum.flat_map(days, fn day ->
      schedule = resolve_schedule(day)
      items =
        Enum.flat_map(schedule.routines, fn routine ->
          Enum.flat_map(routine.sections, fn section ->
            Enum.filter(section.checklist_items, predicate)
          end)
        end)
      Enum.map(items, &{day.date, &1})
    end)
  end

  # ── Render ────────────────────────────────────────────────────────────────────

  @impl true
  def render(assigns) do
    ~H"""
    <div class="flex h-screen overflow-hidden">
      <.admin_sidebar current_url={@current_url} show_nav={@show_nav} />
      <div class="flex-1 flex min-w-0 overflow-hidden">
        <main class="flex-1 min-w-0 overflow-y-auto p-6 border-r border-base-300">
          <SheetworkWeb.Layouts.flash_group flash={@flash} />
          <div class="flex items-center gap-3 mb-5">
            <.link navigate={~p"/admin/inspect"} class="text-sm text-base-content/50 hover:text-base-content">
              ← Weeks
            </.link>
            <h1 class="text-xl font-semibold flex-1">
              Week of <%= format_week_range(@week.start_date, @week.end_date) %>
            </h1>
          </div>

<.week_slots_panel week={@week} />

          <.daily_insertions_panel days={@days} week={@week} />

          <div class="border border-base-300 rounded">
            <div class="flex items-center gap-3 px-4 py-2 bg-base-200 rounded-t">
              <button phx-click="toggle_routines" class="font-semibold text-sm flex-1 text-left">
                Daily Routines <%= if @show_routines, do: "▾", else: "▸" %>
              </button>
              <label class="flex items-center gap-1.5 text-sm cursor-pointer">
                <input
                  type="checkbox"
                  class="checkbox checkbox-sm"
                  checked={@resolved}
                  phx-click="toggle_resolved"
                />
                Resolved
              </label>
            </div>
            <div :if={@show_routines} class="space-y-2 p-2">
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
        <div class="w-[620px] shrink-0">
          <iframe
            src={~p"/worksheets/weekly/week-#{Date.to_iso8601(@week.start_date)}?t=#{@t}"}
            class="w-full h-full border-none"
          />
        </div>
      </div>
    </div>
    """
  end

  # ── Week slots panel ──────────────────────────────────────────────────────────

  defp week_slots_panel(%{week: %{week_slots: slots, config: config, days: days}} = assigns)
       when is_list(slots) and is_map(config) do
    slot_types = get_in(config, ["slot_types"]) || %{}
    by_type = Map.new(slots, &{&1.slot_type, &1})
    inbox = Map.get(by_type, "inbox")

    {scheduled_counts, scheduled_items, untagged_items} = compute_scheduled_data(days, slot_types)
    appointment_items = collect_resolved_items(days, & &1.appointment)

    all_week =
      slot_types
      |> Enum.filter(fn {name, cfg} -> cfg["scope"] in ["week", "week-suggestions"] and name != "inbox" end)
      |> Enum.with_index()
      |> Enum.map(fn {{name, _cfg}, i} ->
        slot = Map.get(by_type, name, %{slot_type: name, items: [], position: i})
        cfg = slot_types[name] || %{}
        {slot, cfg}
      end)

    visible_week_slot? = fn {slot, cfg} ->
      count = Map.get(scheduled_counts, slot.slot_type, 0)
      {min, _} = parse_target(cfg["target"])
      slot.items != [] or count > 0 or (min != nil and min > 0)
    end

    important_slots =
      all_week
      |> Enum.filter(fn {_slot, cfg} -> cfg["scope"] == "week" and cfg["important"] == true end)
      |> Enum.filter(visible_week_slot?)
      |> Enum.map(fn {slot, _} -> slot end)

    regular_slots =
      all_week
      |> Enum.filter(fn {_slot, cfg} -> cfg["scope"] == "week" and cfg["important"] != true end)
      |> Enum.filter(visible_week_slot?)
      |> Enum.map(fn {slot, _} -> slot end)

    could_do =
      all_week
      |> Enum.filter(fn {_slot, cfg} -> cfg["scope"] == "week-suggestions" end)
      |> Enum.reject(fn {slot, _} -> slot.items == [] end)
      |> Enum.map(fn {slot, _} -> slot end)

    slot_tag_names =
      slot_types
      |> Enum.flat_map(fn {_name, cfg} -> cfg["tags"] || [] end)
      |> MapSet.new()

    assigns =
      assign(assigns,
        inbox: inbox,
        appointment_items: appointment_items,
        important_slots: important_slots,
        regular_slots: regular_slots,
        could_do: could_do,
        untagged_items: untagged_items,
        slot_types: slot_types,
        slot_tag_names: slot_tag_names,
        scheduled_counts: scheduled_counts,
        scheduled_items: scheduled_items
      )

    ~H"""
    <div class="mb-5 space-y-4">
      <div :if={@inbox || @untagged_items != []} class="flex gap-2 items-stretch">
        <.inbox_panel :if={@inbox} inbox={@inbox} slot_types={@slot_types} />
        <div :if={@untagged_items != []} class="flex flex-col flex-1">
          <div class="flex items-center gap-2 mb-2">
            <h2 class="text-xs font-bold uppercase tracking-wider text-base-content/40">
              Un-tagged
            </h2>
            <span class="badge badge-sm badge-warning shrink-0">+<%= length(@untagged_items) %></span>
          </div>
          <div class="border border-base-300 rounded p-3 flex-1">
            <ul class="space-y-0.5">
              <li :for={item <- @untagged_items} class="text-sm">
                <div class="flex items-baseline gap-1 flex-wrap">
                  <span class="text-base-content/30 shrink-0">·</span>
                  <%= item.text %>
                  <span
                    :for={tag <- Enum.filter(item.tags || [], fn t -> not MapSet.member?(@slot_tag_names, t["name"]) end)}
                    class="badge badge-xs badge-warning font-mono"
                  ><%= tag["name"] %></span>
                </div>
                <ul :if={item.children != []} class="ml-3 mt-0.5 space-y-0.5">
                  <li :for={child <- Enum.sort_by(item.children, & &1.position)} class="flex items-baseline gap-1">
                    <span class="text-base-content/30 shrink-0">·</span>
                    <%= child.text %>
                  </li>
                </ul>
              </li>
            </ul>
          </div>
        </div>
      </div>

      <div :if={@appointment_items != []}>
        <div class="flex items-center gap-2 mb-2">
          <h2 class="text-xs font-bold uppercase tracking-wider text-base-content/40">
            Appointments
          </h2>
          <span class="badge badge-sm badge-ghost shrink-0"><%= length(@appointment_items) %></span>
        </div>
        <div class="border border-base-300 rounded p-3">
          <ul class="space-y-0.5">
            <li :for={{_date, item} <- @appointment_items} class="text-sm flex items-baseline gap-1">
              <span class="text-base-content/30 shrink-0">·</span>
              <%= item.text %>
            </li>
          </ul>
        </div>
      </div>

      <div :if={@important_slots != []}>
        <h2 class="text-xs font-bold uppercase tracking-wider text-base-content/40 mb-2">
          Important
        </h2>
        <div class="grid grid-cols-2 gap-2 sm:grid-cols-3">
          <.slot_card :for={slot <- @important_slots} slot={slot} slot_types={@slot_types} scheduled_counts={@scheduled_counts} scheduled_items={@scheduled_items} />
        </div>
      </div>

      <div :if={@regular_slots != []}>
        <h2 class="text-xs font-bold uppercase tracking-wider text-base-content/40 mb-2">
          Week Slots
        </h2>
        <div class="grid grid-cols-2 gap-2 sm:grid-cols-3">
          <.slot_card :for={slot <- @regular_slots} slot={slot} slot_types={@slot_types} scheduled_counts={@scheduled_counts} scheduled_items={@scheduled_items} />
        </div>
      </div>

      <div :if={@could_do != []}>
        <h2 class="text-xs font-bold uppercase tracking-wider text-base-content/40 mb-2">
          Week Suggestions
        </h2>
        <div class="grid grid-cols-2 gap-2 sm:grid-cols-3">
          <.slot_card :for={slot <- @could_do} slot={slot} slot_types={@slot_types} scheduled_counts={@scheduled_counts} scheduled_items={@scheduled_items} />
        </div>
      </div>

    </div>
    """
  end

  defp week_slots_panel(assigns), do: ~H""

  defp slot_card(assigns) do
    ~H"""
    <% display_items = if @slot.items != [], do: @slot.items, else: Map.get(@scheduled_items, @slot.slot_type, []) %>
    <div class="border border-base-300 rounded p-3">
      <div class="flex items-start justify-between gap-2 mb-1.5">
        <span class="font-semibold text-sm">
          <%= if label = slot_label(@slot.slot_type, @slot_types) do %>
            <%= label %>
          <% else %>
            <span class="text-error font-mono font-normal">unknown: <%= @slot.slot_type %></span>
          <% end %>
        </span>
        <.slot_badge slot={@slot} slot_types={@slot_types} scheduled_counts={@scheduled_counts} />
      </div>
      <div :if={display_items == []} class="text-xs text-base-content/30 italic">empty</div>
      <ul class="space-y-0.5">
        <li :for={item <- Enum.sort_by(display_items, & &1.position)} class="text-sm">
          <div class="flex items-baseline gap-1">
            <span class="text-base-content/30 shrink-0">·</span>
            <%= item.text %>
          </div>
          <ul :if={Map.get(item, :children, []) != []} class="ml-3 mt-0.5 space-y-0.5">
            <li :for={child <- Enum.sort_by(item.children, & &1.position)} class="flex items-baseline gap-1">
              <span class="text-base-content/30 shrink-0">·</span>
              <%= child.text %>
            </li>
          </ul>
        </li>
      </ul>
    </div>
    """
  end

  defp inbox_panel(assigns) do
    # Group by short_name (the YAML sub-key), sort with "inbox" first then alpha.
    sections =
      assigns.inbox.items
      |> Enum.group_by(& &1.short_name)
      |> Enum.sort_by(fn {name, _} -> if name in [nil, "inbox"], do: "", else: name end)

    assigns = assign(assigns, sections: sections)

    ~H"""
    <div class="flex flex-col flex-1">
      <div class="flex items-center gap-2 mb-2">
        <h2 class="text-xs font-bold uppercase tracking-wider text-base-content/40">
          Inbox
        </h2>
        <span :if={@inbox.items != []} class="badge badge-sm badge-warning shrink-0">
          +<%= length(@inbox.items) %>
        </span>
      </div>
      <div class="border border-base-300 rounded p-3 space-y-3 flex-1">
        <div :if={@inbox.items == []} class="text-sm text-base-content/30 italic">empty</div>
        <div :for={{section, items} <- @sections}>
          <div
            :if={section not in [nil, "inbox"]}
            class="text-xs font-semibold uppercase tracking-wider text-base-content/40 mb-1"
          >
            <%= slot_label(section, @slot_types) || section %>
          </div>
          <ul class="space-y-0.5">
            <li :for={item <- Enum.sort_by(items, & &1.position)} class="text-sm flex items-baseline gap-2">
              <span class="text-base-content/30 shrink-0">·</span>
              <span>
                <%= item.text %>
                <span :if={item.tags && item.tags != []} class="inline-flex gap-1 ml-1">
                  <span
                    :for={tag <- item.tags}
                    class="badge badge-xs badge-ghost font-mono"
                  ><%= tag["name"] %></span>
                </span>
              </span>
            </li>
          </ul>
        </div>
      </div>
    </div>
    """
  end

  defp slot_label(slot_type, slot_types) do
    get_in(slot_types, [slot_type, "label"])
  end

  defp slot_badge(%{slot: slot, slot_types: slot_types, scheduled_counts: scheduled_counts} = assigns) do
    cfg = slot_types[slot.slot_type] || %{}
    count = Map.get(scheduled_counts, slot.slot_type, 0)
    {min, max} = parse_target(cfg["target"])

    {kind, n} =
      cond do
        min == nil                   -> {:none, 0}
        count < min                  -> {:under, min - count}
        max != nil and count > max   -> {:over, count - max}
        true                         -> {:met, 0}
      end

    assigns = assign(assigns, kind: kind, n: n)

    ~H"""
    <span :if={@kind == :under} class="badge badge-sm badge-warning shrink-0">-<%= @n %></span>
    <span :if={@kind == :met}   class="badge badge-sm badge-success shrink-0">✓</span>
    <span :if={@kind == :over}  class="badge badge-sm badge-warning shrink-0">+<%= @n %></span>
    """
  end

  # Collect insertion items (across all days) matching each slot type's tag list.
  # Returns {counts_map, items_map, untagged_items}.
  # untagged_items: no tags and not an appointment.
  defp compute_scheduled_data(days, slot_types) do
    all_items =
      Enum.flat_map(days, fn day ->
        Enum.flat_map(day.insertions, & &1.insertion_items)
      end)

    slot_items =
      Map.new(slot_types, fn {name, cfg} ->
        tags = cfg["tags"] || []
        matched =
          if tags == [] do
            []
          else
            Enum.filter(all_items, fn item ->
              item_tag_names = Enum.map(item.tags || [], & &1["name"])
              Enum.any?(tags, &(&1 in item_tag_names))
            end)
          end
        {name, matched}
      end)

    counts = Map.new(slot_items, fn {name, items} -> {name, length(items)} end)

    slot_tag_names =
      slot_types
      |> Enum.flat_map(fn {_name, cfg} -> cfg["tags"] || [] end)
      |> MapSet.new()

    untagged_items =
      Enum.flat_map(days, fn day ->
        Enum.flat_map(day.insertions, fn ins ->
          Enum.filter(ins.insertion_items, fn item ->
            item_tag_names = Enum.map(item.tags || [], & &1["name"])
            not item.appointment and
              not Enum.any?(item_tag_names, &MapSet.member?(slot_tag_names, &1))
          end)
        end)
      end)

    {counts, slot_items, untagged_items}
  end

  defp parse_target(nil), do: {nil, nil}
  defp parse_target(n) when is_integer(n), do: {n, nil}
  defp parse_target(s) when is_binary(s) do
    case String.split(s, "-") do
      [a, b] -> {String.to_integer(a), String.to_integer(b)}
      [a] -> {String.to_integer(a), nil}
    end
  end

  # ── Daily insertions panel ────────────────────────────────────────────────────

  defp daily_insertions_panel(%{days: days, week: week} = assigns) do
    slot_types = get_in(week.config, ["slot_types"]) || %{}
    assigns = assign(assigns, slot_types: slot_types)

    ~H"""
    <div class="mb-5">
      <h2 class="text-xs font-bold uppercase tracking-wider text-base-content/40 mb-2">
        Daily Schedule
      </h2>
      <div class="grid grid-cols-7 gap-2">
        <.day_insertion_card :for={day <- @days} day={day} slot_types={@slot_types} />
      </div>
    </div>
    """
  end

  defp day_insertion_card(assigns) do
    day = assigns.day
    schedule = resolve_schedule(day)

    appointments =
      Enum.flat_map(schedule.routines, fn routine ->
        Enum.flat_map(routine.sections, fn section ->
          Enum.filter(section.checklist_items, & &1.appointment)
        end)
      end)

    insertions =
      day.insertions
      |> Enum.map(fn ins -> %{ins | insertion_items: Enum.reject(ins.insertion_items, & &1.appointment)} end)
      |> Enum.reject(fn ins -> ins.insertion_items == [] end)

    assigns = assign(assigns, insertions: insertions, appointments: appointments)

    ~H"""
    <div class="border border-base-300 rounded p-2 min-h-16">
      <div class="text-xs font-semibold text-center mb-1.5">
        <%= day_abbrev(@day.date) %>
      </div>
      <div :if={@insertions == [] and @appointments == []} class="text-xs text-base-content/30 italic text-center">—</div>
      <div class="space-y-2">
        <ul :if={@appointments != []} class="space-y-0.5">
          <li :for={appt <- @appointments} class="text-xs font-semibold leading-tight flex gap-1">
            <span class="text-base-content/30 shrink-0">·</span><%= appt.text %>
          </li>
        </ul>
        <div :for={ins <- @insertions}>
          <div class="text-xs font-medium leading-none mb-0.5">
            <%= if label = slot_label(ins.name, @slot_types) do %>
              <span class="text-base-content/40"><%= label %></span>
            <% else %>
              <span class="text-error font-mono">unknown: <%= ins.name %></span>
            <% end %>
          </div>
          <ul class="space-y-0.5">
            <li
              :for={item <- Enum.sort_by(ins.insertion_items, & &1.position)}
              class={["text-xs leading-tight", if(item.important or item.appointment, do: "font-semibold")]}
            >
              <div class="flex gap-1"><span class="text-base-content/30 shrink-0">·</span><%= item.text %></div>
              <ul :if={item.children != []} class="ml-2 space-y-0.5">
                <li
                  :for={child <- Enum.sort_by(item.children, & &1.position)}
                  class={["text-xs leading-tight flex gap-1", if(child.important, do: "font-semibold")]}
                >
                  <span class="text-base-content/30 shrink-0">·</span><%= child.text %>
                </li>
              </ul>
            </li>
          </ul>
        </div>
      </div>
    </div>
    """
  end

  defp day_abbrev(date) do
    Enum.at(~w[Mon Tue Wed Thu Fri Sat Sun], Date.day_of_week(date) - 1)
  end

  defp format_week_range(start_date, end_date) do
    Builder.format_date_range(start_date, end_date)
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
        <ul :if={is_list(@item.children) and @item.children != []} class="ml-4 mt-0.5 space-y-0.5">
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
    <nav class={["shrink-0 bg-base-200 border-r border-base-300 overflow-y-auto", if(@show_nav, do: "w-56 p-2", else: "w-10 p-1")]}>
      <button
        phx-click="toggle_nav"
        class="w-full flex items-center justify-center h-8 rounded hover:bg-base-300 text-base-content/50 hover:text-base-content mb-1 text-xs font-mono"
        title={if @show_nav, do: "Collapse", else: "Expand"}
      >
        <%= if @show_nav, do: "«", else: "»" %>
      </button>
      <div :if={@show_nav} class="space-y-0.5">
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
      </div>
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
