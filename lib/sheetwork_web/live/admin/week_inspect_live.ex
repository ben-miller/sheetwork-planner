defmodule SheetworkWeb.Admin.WeekInspectLive do
  use SheetworkWeb, :live_view

  import Ecto.Query

  alias Sheetwork.Repo
  alias Sheetwork.Schema.{Week, Task, SlotTrack, SchedulingTarget}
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
      week_slot_containers: [:slot_track, tasks: :children],
      reflection_prompts: [],
      days: [
        :tags,
        insertion_containers: [:slot_track, tasks: :children],
        schedule: [
          routines: [container: [tasks: [:children, :slot_track]]]
        ]
      ]
    ])
  end

  # ── Tag-based schedule resolution ─────────────────────────────────────────────

  defp resolve_schedule(day) do
    day_tag_names = MapSet.new(day.tags, & &1.name)

    routines =
      day.schedule.routines
      |> Enum.reject(&(&1.name == "Core Habits"))
      |> Enum.filter(&matches_tags?(&1, day_tag_names))
      |> Enum.map(fn routine ->
        all_tasks = routine_tasks(routine)

        tasks =
          all_tasks
          |> Enum.filter(&matches_tags?(&1, day_tag_names))
          |> Enum.flat_map(&expand_item(&1, day.insertion_containers))

        %{routine | tasks: tasks}
      end)

    %{day.schedule | routines: routines}
  end

  defp matches_tags?(item, day_tag_names) do
    pass_only =
      if item.only_tags == [],
        do: true,
        else: Enum.any?(item.only_tags, &MapSet.member?(day_tag_names, &1))

    pass_except =
      if item.except_tags == [],
        do: true,
        else: not Enum.any?(item.except_tags, &MapSet.member?(day_tag_names, &1))

    pass_only and pass_except
  end

  defp expand_item(%Task{kind: :slot} = item, insertion_containers) do
    case Enum.find(insertion_containers, &(&1.slot_track_id == item.slot_track_id)) do
      nil ->
        []

      ins ->
        tasks = insertion_tasks(ins)
        display = ins.slot_track && ins.slot_track.display_name
        items =
          Enum.map(tasks, fn t ->
            %Task{
              kind:        :item,
              order_key:   t.order_key,
              text:        t.text,
              important:   item.important or t.important,
              appointment: t.appointment,
              only_tags:   [],
              except_tags: [],
              children:    []
            }
          end)

        if display && items != [] do
          [%Task{
            kind:        :item,
            order_key:   item.order_key,
            text:        display,
            important:   item.important,
            only_tags:   [],
            except_tags: [],
            children:    items
          }]
        else
          items
        end
    end
  end

  defp expand_item(%Task{kind: :item} = item, insertions) do
    children =
      case item.children do
        list when is_list(list) -> list
        _ -> []
      end
    if children != [] do
      expanded = Enum.flat_map(children, &expand_item(&1, insertions))
      [%{item | children: expanded}]
    else
      [item]
    end
  end

  defp expand_item(%Task{kind: kind} = item, _insertions)
       when kind in [:separator, :hint], do: [item]

  defp expand_item(item, _insertions), do: [item]

  defp collect_resolved_items(days, predicate) do
    Enum.flat_map(days, fn day ->
      schedule = resolve_schedule(day)
      items =
        Enum.flat_map(schedule.routines, fn routine ->
          (routine.tasks || []) |> Enum.filter(predicate)
        end)
      Enum.map(items, &{day.date, &1})
    end)
  end

  # Returns the task list for a routine.
  defp routine_tasks(%{tasks: tasks}) when is_list(tasks) and tasks != [],
    do: tasks |> Enum.filter(&is_nil(&1.parent_id)) |> Enum.sort_by(& &1.order_key)
  defp routine_tasks(%{container: %{tasks: tasks}}) when is_list(tasks),
    do: tasks |> Enum.filter(&is_nil(&1.parent_id)) |> Enum.sort_by(& &1.order_key)
  defp routine_tasks(_), do: []

  defp insertion_tasks(%{tasks: tasks}) when is_list(tasks) and tasks != [], do: Enum.sort_by(tasks, & &1.order_key)
  defp insertion_tasks(%{container: %{tasks: tasks}}) when is_list(tasks), do: Enum.sort_by(tasks, & &1.order_key)
  defp insertion_tasks(_), do: []

  # ── Render ────────────────────────────────────────────────────────────────────

  @impl true
  def render(assigns) do
    ~H"""
    <div class="grid grid-cols-[auto_1fr_40vw] h-screen overflow-hidden">
      <.admin_sidebar current_url={@current_url} show_nav={@show_nav} />
        <main class="overflow-y-auto p-6 border-r border-base-300 min-w-0">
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
        <div class="min-h-0 overflow-hidden">
          <iframe
            src={~p"/worksheets/weekly/week-#{Date.to_iso8601(@week.start_date)}?t=#{@t}"}
            class="w-full h-full border-none"
          />
        </div>
    </div>
    """
  end

  # ── Week slots panel ──────────────────────────────────────────────────────────

  defp week_slots_panel(%{week: %{week_slot_containers: slots, config: config, days: days}} = assigns)
       when is_list(slots) and is_map(config) do
    slot_tracks = Repo.all(from st in SlotTrack, order_by: st.name)
    sched_targets = Repo.all(from st in SchedulingTarget, order_by: st.name)
    target_cfg = Map.new(sched_targets, fn st -> {st.name, %{"target" => st.target}} end)
    slot_types = Map.new(slot_tracks, fn st ->
      cfg = %{"scope" => st.scope, "label" => st.display_name || st.name}
      cfg = Map.merge(cfg, Map.get(target_cfg, st.name, %{}))
      {st.name, cfg}
    end)
    by_type = Map.new(slots, fn c -> {(c.slot_track && c.slot_track.name) || "", c} end)
    inbox = Map.get(by_type, "inbox")

    {scheduled_counts, scheduled_items, untagged_items} = compute_scheduled_data(days, target_cfg)
    appointment_items = collect_resolved_items(days, & &1.appointment)

    all_week =
      slots
      |> Enum.filter(fn c ->
        name = (c.slot_track && c.slot_track.name) || ""
        name != "inbox"
      end)
      |> Enum.with_index()
      |> Enum.map(fn {container, _i} ->
        name = (container.slot_track && container.slot_track.name) || ""
        cfg = slot_types[name] || %{}
        {container, cfg}
      end)

    visible_week_slot? = fn {slot, cfg} ->
      name = (slot.slot_track && slot.slot_track.name) || ""
      count = Map.get(scheduled_counts, name, 0)
      {min, _} = parse_target(cfg["target"])
      slot_tasks_list = slot_tasks(slot)
      slot_tasks_list != [] or count > 0 or (min != nil and min > 0)
    end

    important_slots =
      all_week
      |> Enum.filter(fn {_slot, cfg} -> cfg["important"] == true end)
      |> Enum.filter(visible_week_slot?)
      |> Enum.map(fn {slot, _} -> slot end)

    regular_slots =
      all_week
      |> Enum.filter(fn {_slot, cfg} -> cfg["important"] != true end)
      |> Enum.filter(visible_week_slot?)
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
                    :for={tag <- Enum.filter(item.satisfies || [], fn t -> not MapSet.member?(@slot_tag_names, t) end)}
                    class="badge badge-xs badge-warning font-mono"
                  ><%= tag %></span>
                </div>
                <ul :if={is_list(item.children) and item.children != []} class="ml-3 mt-0.5 space-y-0.5">
                  <li :for={child <- Enum.sort_by(item.children, & &1.order_key)} class="flex items-baseline gap-1">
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

    </div>
    """
  end

  defp week_slots_panel(assigns), do: ~H""

  defp slot_card(assigns) do
    ~H"""
    <% slot_name = (@slot.slot_track && @slot.slot_track.name) || "" %>
    <% display_tasks = if slot_tasks(@slot) != [], do: slot_tasks(@slot), else: Map.get(@scheduled_items, slot_name, []) %>
    <div class="border border-base-300 rounded p-3">
      <div class="flex items-start justify-between gap-2 mb-1.5">
        <span class="font-semibold text-sm">
          <%= if label = slot_label(slot_name, @slot_types) do %>
            <%= label %>
          <% else %>
            <span class="text-error font-mono font-normal">unknown: <%= slot_name %></span>
          <% end %>
        </span>
        <.slot_badge slot={@slot} slot_name={slot_name} slot_types={@slot_types} scheduled_counts={@scheduled_counts} />
      </div>
      <div :if={display_tasks == []} class="text-xs text-base-content/30 italic">empty</div>
      <ul class="space-y-0.5">
        <li :for={task <- Enum.sort_by(display_tasks, & &1.order_key)} class="text-sm">
          <div class="flex items-baseline gap-1">
            <span class="text-base-content/30 shrink-0">·</span>
            <%= task.text %>
          </div>
        </li>
      </ul>
    </div>
    """
  end

  defp inbox_panel(assigns) do
    inbox_tasks = slot_tasks(assigns.inbox)
    sections =
      inbox_tasks
      |> Enum.group_by(& &1.short_name)
      |> Enum.sort_by(fn {name, _} -> if name in [nil, "inbox"], do: "", else: name end)

    assigns = assign(assigns, sections: sections, inbox_tasks: inbox_tasks)

    ~H"""
    <div class="flex flex-col flex-1">
      <div class="flex items-center gap-2 mb-2">
        <h2 class="text-xs font-bold uppercase tracking-wider text-base-content/40">
          Inbox
        </h2>
        <span :if={@inbox_tasks != []} class="badge badge-sm badge-warning shrink-0">
          +<%= length(@inbox_tasks) %>
        </span>
      </div>
      <div class="border border-base-300 rounded p-3 space-y-3 flex-1">
        <div :if={@inbox_tasks == []} class="text-sm text-base-content/30 italic">empty</div>
        <div :for={{section, tasks} <- @sections}>
          <div
            :if={section not in [nil, "inbox"]}
            class="text-xs font-semibold uppercase tracking-wider text-base-content/40 mb-1"
          >
            <%= slot_label(section, @slot_types) || section %>
          </div>
          <ul class="space-y-0.5">
            <li :for={task <- Enum.sort_by(tasks, & &1.order_key)} class="text-sm flex items-baseline gap-2">
              <span class="text-base-content/30 shrink-0">·</span>
              <span>
                <%= task.text %>
                <span :if={task.satisfies && task.satisfies != []} class="inline-flex gap-1 ml-1">
                  <span
                    :for={tag <- task.satisfies}
                    class="badge badge-xs badge-ghost font-mono"
                  ><%= tag %></span>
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

  defp slot_badge(%{slot: _slot, slot_name: slot_name, slot_types: slot_types, scheduled_counts: scheduled_counts} = assigns) do
    cfg = slot_types[slot_name] || %{}
    count = Map.get(scheduled_counts, slot_name, 0)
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

  # Collect insertion tasks across all days, matching each scheduling target by name.
  defp compute_scheduled_data(days, target_cfg) do
    all_tasks =
      Enum.flat_map(days, fn day ->
        Enum.flat_map(day.insertion_containers, &insertion_tasks/1)
      end)

    slot_tasks_map =
      Map.new(target_cfg, fn {name, _cfg} ->
        matched = Enum.filter(all_tasks, fn task -> name in (task.satisfies || []) end)
        {name, matched}
      end)

    counts = Map.new(slot_tasks_map, fn {name, tasks} -> {name, length(tasks)} end)

    target_names = MapSet.new(Map.keys(target_cfg))

    untagged_items =
      Enum.flat_map(days, fn day ->
        Enum.flat_map(day.insertion_containers, fn ins ->
          Enum.filter(insertion_tasks(ins), fn task ->
            not task.appointment and
              not Enum.any?(task.satisfies || [], &MapSet.member?(target_names, &1))
          end)
        end)
      end)

    {counts, slot_tasks_map, untagged_items}
  end

  defp slot_tasks(%{tasks: tasks}) when is_list(tasks) and tasks != [], do: Enum.sort_by(tasks, & &1.order_key)
  defp slot_tasks(%{container: %{tasks: tasks}}) when is_list(tasks), do: Enum.sort_by(tasks, & &1.order_key)
  defp slot_tasks(_), do: []

  defp parse_target(nil), do: {nil, nil}
  defp parse_target(n) when is_integer(n), do: {n, nil}
  defp parse_target(s) when is_binary(s) do
    case String.split(s, "-") do
      [a, b] -> {String.to_integer(a), String.to_integer(b)}
      [a] -> {String.to_integer(a), nil}
    end
  end

  # ── Daily insertions panel ────────────────────────────────────────────────────

  defp daily_insertions_panel(%{week: _week} = assigns) do
    slot_tracks = Repo.all(from st in SlotTrack, order_by: st.name)
    slot_registry = Map.new(slot_tracks, fn st ->
      {st.name, %{"label" => st.display_name || st.name}}
    end)
    slot_types = slot_registry
    assigns = assign(assigns, slot_types: slot_types, slot_registry: slot_registry)

    ~H"""
    <div class="mb-5">
      <h2 class="text-xs font-bold uppercase tracking-wider text-base-content/40 mb-2">
        Daily Schedule
      </h2>
      <div class="grid grid-cols-7 gap-2">
        <.day_insertion_card :for={day <- @days} day={day} slot_types={@slot_types} slot_registry={@slot_registry} />
      </div>
    </div>
    """
  end

  defp day_insertion_card(assigns) do
    day = assigns.day
    schedule = resolve_schedule(day)

    appointments =
      Enum.flat_map(schedule.routines, fn routine ->
        (routine.tasks || []) |> Enum.filter(& &1.appointment)
      end)

    insertions =
      day.insertion_containers
      |> Enum.map(fn ins ->
        tasks = insertion_tasks(ins) |> Enum.reject(& &1.appointment)
        %{ins | tasks: tasks}
      end)
      |> Enum.reject(fn ins -> ins.tasks == [] end)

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
          <% ins_name = (ins.slot_track && ins.slot_track.name) || "" %>
          <div class="text-xs font-medium leading-none mb-0.5">
            <%= if label = slot_label(ins_name, @slot_types) || slot_label(ins_name, @slot_registry) do %>
              <span class="text-base-content/40"><%= label %></span>
            <% else %>
              <span class="text-error font-mono">unknown: <%= ins_name %></span>
            <% end %>
          </div>
          <ul class="space-y-0.5">
            <li
              :for={task <- Enum.sort_by(ins.tasks, & &1.order_key)}
              class={["text-xs leading-tight", if(task.important or task.appointment, do: "font-semibold")]}
            >
              <div class="flex gap-1"><span class="text-base-content/30 shrink-0">·</span><%= task.text %></div>
              <ul :if={is_list(task.children) and task.children != []} class="ml-2 space-y-0.5">
                <li
                  :for={child <- Enum.sort_by(task.children, & &1.order_key)}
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
          <% ins_name = (ins.slot_track && ins.slot_track.name) || "" %>
          <% ins_display = ins.slot_track && ins.slot_track.display_name %>
          <span class="font-mono font-semibold"><%= ins_name %></span>
          <span :if={ins_display} class="text-base-content/50 ml-1">
            "<%= ins_display %>"
          </span>
          <ul class="ml-4 mt-0.5 space-y-0.5">
            <li
              :for={task <- Enum.sort_by(insertion_tasks(ins), & &1.order_key)}
              class="flex items-center gap-1"
            >
              <span class="text-base-content/30">·</span>
              <span class={if task.important, do: "font-semibold"}><%= task.text %></span>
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
              only:<%= t %>
            </span>
            <span :for={t <- routine.except_tags} class="badge badge-xs badge-warning">
              except:<%= t %>
            </span>
          </div>
          <ul class="ml-4 space-y-0.5">
            <.render_task
              :for={task <- routine_tasks(routine)}
              task={task}
            />
          </ul>
        </div>
      </div>
    </div>
    """
  end

  defp render_task(%{task: %Task{kind: :separator}} = assigns) do
    ~H"""
    <li class="flex items-center gap-2 py-0.5">
      <div class="flex-1 border-t border-base-300" />
      <span :if={@task.text} class="text-xs text-base-content/40 italic shrink-0"><%= @task.text %></span>
      <div :if={@task.text} class="flex-1 border-t border-base-300" />
    </li>
    """
  end

  defp render_task(assigns) do
    ~H"""
    <li class="flex items-start gap-1">
      <span class="text-base-content/30 shrink-0 mt-px"><%= task_prefix(@task.kind) %></span>
      <div>
        <span class={if @task.important, do: "font-semibold"}>
          <span :if={@task.kind == :slot} class="font-mono text-primary">
            insert:<%= (@task.slot_track && @task.slot_track.name) || @task.slot_name %>
          </span>
          <span :if={@task.kind == :hint} class="italic text-base-content/60"><%= @task.text %></span>
          <span :if={@task.kind not in [:slot, :hint]}><%= @task.text %></span>
        </span>
        <.tag_badges only={@task.only_tags} except={@task.except_tags} />
        <ul :if={is_list(@task.children) and @task.children != []} class="ml-4 mt-0.5 space-y-0.5">
          <.render_task
            :for={child <- Enum.sort_by(@task.children, & &1.order_key)}
            task={child}
          />
        </ul>
      </div>
    </li>
    """
  end

  defp tag_badges(assigns) do
    ~H"""
    <span class="inline-flex gap-1 ml-1">
      <span :for={t <- @only} class="badge badge-xs badge-info">only:<%= t %></span>
      <span :for={t <- @except} class="badge badge-xs badge-warning">except:<%= t %></span>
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

  defp task_prefix(:slot), do: "→"
  defp task_prefix(:hint), do: "?"
  defp task_prefix(_), do: "·"
end
