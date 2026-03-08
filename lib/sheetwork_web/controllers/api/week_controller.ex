defmodule SheetworkWeb.Api.WeekController do
  use SheetworkWeb, :controller

  import Ecto.Query

  alias Sheetwork.Repo
  alias Sheetwork.Schema.{Week, Task}

  # ── Actions ───────────────────────────────────────────────────────────────────

  def index(conn, _params) do
    weeks =
      Repo.all(from w in Week, order_by: [desc: w.start_date])
      |> Enum.map(&%{start_date: Date.to_iso8601(&1.start_date), end_date: Date.to_iso8601(&1.end_date)})

    json(conn, %{weeks: weeks})
  end

  def current(conn, _params) do
    today = Date.utc_today()

    case Repo.one(
           from w in Week,
             where: w.start_date <= ^today and w.end_date >= ^today,
             limit: 1
         ) do
      nil ->
        conn |> put_status(404) |> json(%{error: "No current week found"})

      week ->
        show(conn, %{"start_date" => Date.to_iso8601(week.start_date)})
    end
  end

  def show(conn, %{"start_date" => start_date_str}) do
    start_date = Date.from_iso8601!(start_date_str)
    week = load_week(start_date)
    json(conn, %{week: week_json(week)})
  rescue
    Ecto.NoResultsError -> conn |> put_status(404) |> json(%{error: "Week not found"})
    ArgumentError -> conn |> put_status(400) |> json(%{error: "Invalid date format"})
  end

  # ── Data loading ───────────────────────────────────────────────────────────────

  defp load_week(start_date) do
    Repo.get_by!(Week, start_date: start_date)
    |> Repo.preload([
      :quote,
      week_slots: [container: [tasks: :children]],
      days: [
        :tags,
        insertions: [container: [tasks: :children]],
        schedule: [
          routines: [container: [tasks: :children]]
        ]
      ]
    ])
  end

  # ── Serialization ─────────────────────────────────────────────────────────────

  defp week_json(week) do
    days = Enum.sort_by(week.days, &Date.to_erl(&1.date))
    slot_types = get_in(week.config, ["slot_targets"]) || %{}

    {scheduled_counts, scheduled_items, untagged_items} =
      compute_scheduled_data(days, slot_types)

    appointment_items = collect_appointment_items(days)

    %{
      id: week.id,
      start_date: Date.to_iso8601(week.start_date),
      end_date: Date.to_iso8601(week.end_date),
      config: week.config,
      week_slots: Enum.sort_by(week.week_slots, & &1.position) |> Enum.map(&week_slot_json/1),
      days: Enum.map(days, &day_json/1),
      scheduled_counts: scheduled_counts,
      scheduled_items: Map.new(scheduled_items, fn {k, tasks} -> {k, Enum.map(tasks, &task_json/1)} end),
      appointment_items: Enum.map(appointment_items, fn {date, task} ->
        %{date: Date.to_iso8601(date), task: task_json(task)}
      end),
      untagged_items: Enum.map(untagged_items, &task_json/1)
    }
  end

  defp day_json(day) do
    tag_names = Enum.map(day.tags, & &1.name)
    day_tag_set = MapSet.new(tag_names)
    {resolved, agenda_items, slot_order} = resolve_schedule(day, day_tag_set)

    %{
      id: day.id,
      date: Date.to_iso8601(day.date),
      day_of_week: day.day_of_week,
      tags: Enum.sort(tag_names),
      insertions: Enum.map(day.insertions, &insertion_json/1),
      resolved_routines: Enum.map(resolved.routines, &routine_json/1),
      slot_order: slot_order,
      agenda_items: agenda_items
    }
  end

  defp insertion_json(ins) do
    %{
      id: ins.id,
      name: ins.name,
      display_name: ins.display_name,
      tasks: ins |> source_tasks() |> Enum.map(&task_json/1)
    }
  end

  defp routine_json(routine) do
    %{
      id: routine.id,
      name: routine.name,
      kind: routine.kind,
      position: routine.position,
      only_tags: routine.only_tags,
      except_tags: routine.except_tags,
      tasks: (routine.tasks || []) |> Enum.map(&task_json/1)
    }
  end

  defp week_slot_json(slot) do
    %{
      id: slot.id,
      slot_type: slot.slot_type,
      position: slot.position,
      tasks: slot |> source_tasks() |> Enum.map(&task_json/1)
    }
  end

  defp task_json(task) do
    %{
      id: task.id,
      kind: task.kind,
      text: task.text,
      order_key: task.order_key,
      important: task.important,
      appointment: task.appointment,
      core_task: task.core_task,
      highlight: task.highlight,
      tags: task.tags || [],
      requires: task.requires || [],
      prefers: task.prefers || [],
      short_name: task.short_name,
      slot_name: task.slot_name,
      only_tags: task.only_tags || [],
      except_tags: task.except_tags || [],
      children: loaded_children(task.children) |> Enum.sort_by(& &1.order_key) |> Enum.map(&task_json/1)
    }
  end

  defp loaded_children(%Ecto.Association.NotLoaded{}), do: []
  defp loaded_children(list) when is_list(list), do: list
  defp loaded_children(_), do: []

  # ── Schedule resolution ────────────────────────────────────────────────────────
  # Returns {schedule, agenda_items, slot_order} in one pass, routines sorted by position.

  defp resolve_schedule(day, day_tag_set) do
    {routines, agenda_items, slot_order} =
      day.schedule.routines
      |> Enum.reject(&(&1.name in ["Core Habits", "Reflection"]))
      |> Enum.filter(&matches_tags?(&1, day_tag_set))
      |> Enum.sort_by(& &1.position)
      |> Enum.reduce({[], [], []}, fn routine, {rs, agenda_acc, slots_acc} ->
        raw_tasks =
          routine
          |> source_tasks()
          |> Enum.filter(&matches_tags?(&1, day_tag_set))

        expanded = Enum.flat_map(raw_tasks, &expand_item(&1, day.insertions))

        agenda = Enum.flat_map(raw_tasks, fn
          %Task{kind: :slot} = item ->
            case Enum.find(day.insertions, &(&1.name == item.slot_name)) do
              nil -> []
              ins -> Enum.map(source_tasks(ins), fn t ->
                %{text: t.text, bold: t.appointment or t.core_task or t.highlight}
              end)
            end
          %Task{kind: :item} = item ->
            if item.appointment or item.core_task or item.highlight,
              do: [%{text: item.text, bold: true}], else: []
          _ -> []
        end)

        slots = Enum.flat_map(raw_tasks, &collect_slot_names/1)

        {rs ++ [%{routine | tasks: expanded}], agenda_acc ++ agenda, slots_acc ++ slots}
      end)

    {%{day.schedule | routines: routines}, agenda_items, slot_order}
  end

  defp matches_tags?(item, day_tag_set) do
    pass_only =
      if item.only_tags == [],
        do: true,
        else: Enum.any?(item.only_tags, &MapSet.member?(day_tag_set, &1))

    pass_except =
      if item.except_tags == [],
        do: true,
        else: not Enum.any?(item.except_tags, &MapSet.member?(day_tag_set, &1))

    pass_only and pass_except
  end

  defp collect_slot_names(%Task{kind: :slot} = item), do: [item.slot_name]
  defp collect_slot_names(%Task{kind: :item} = item) do
    children = case item.children do list when is_list(list) -> list; _ -> [] end
    Enum.flat_map(children, &collect_slot_names/1)
  end
  defp collect_slot_names(_), do: []

  defp expand_item(%Task{kind: :slot} = item, insertions) do
    case Enum.find(insertions, &(&1.name == item.slot_name)) do
      nil ->
        []

      ins ->
        tasks = source_tasks(ins)

        items =
          Enum.map(tasks, fn t ->
            %Task{
              kind: :item,
              order_key: t.order_key,
              text: t.text,
              important: item.important or t.important,
              appointment: t.appointment,
              only_tags: [],
              except_tags: [],
              children: []
            }
          end)

        if ins.display_name && items != [] do
          [%Task{
            kind: :item,
            order_key: item.order_key,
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

  defp expand_item(%Task{kind: :item} = item, insertions) do
    children = case item.children do list when is_list(list) -> list; _ -> [] end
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

  # ── Computed week-level data ───────────────────────────────────────────────────

  defp collect_appointment_items(days) do
    Enum.flat_map(days, fn day ->
      day_tag_set = MapSet.new(day.tags, & &1.name)
      {schedule, _agenda, _slots} = resolve_schedule(day, day_tag_set)

      items =
        Enum.flat_map(schedule.routines, fn routine ->
          (routine.tasks || []) |> Enum.filter(& &1.appointment)
        end)

      Enum.map(items, &{day.date, &1})
    end)
  end

  defp compute_scheduled_data(days, slot_types) do
    all_tasks =
      Enum.flat_map(days, fn day ->
        Enum.flat_map(day.insertions, &source_tasks/1)
      end)

    slot_tasks_map =
      Map.new(slot_types, fn {name, cfg} ->
        tags = cfg["tags"] || []
        matched =
          if tags == [] do
            []
          else
            Enum.filter(all_tasks, fn task ->
              Enum.any?(tags, &(&1 in (task.tags || [])))
            end)
          end

        {name, matched}
      end)

    counts = Map.new(slot_tasks_map, fn {name, tasks} -> {name, length(tasks)} end)

    slot_tag_names =
      slot_types
      |> Enum.flat_map(fn {_name, cfg} -> cfg["tags"] || [] end)
      |> MapSet.new()

    untagged_items =
      Enum.flat_map(days, fn day ->
        Enum.flat_map(day.insertions, fn ins ->
          Enum.filter(source_tasks(ins), fn task ->
            not task.appointment and
              not Enum.any?(task.tags || [], &MapSet.member?(slot_tag_names, &1))
          end)
        end)
      end)

    {counts, slot_tasks_map, untagged_items}
  end

  # Returns the sorted task list for a container-owning entity (insertion, routine, week_slot).
  defp source_tasks(%{tasks: tasks}) when is_list(tasks) and tasks != [],
    do: tasks |> Enum.filter(&is_nil(&1.parent_id)) |> Enum.sort_by(& &1.order_key)
  defp source_tasks(%{container: %{tasks: tasks}}) when is_list(tasks),
    do: tasks |> Enum.filter(&is_nil(&1.parent_id)) |> Enum.sort_by(& &1.order_key)
  defp source_tasks(_), do: []
end
