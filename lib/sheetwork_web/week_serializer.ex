defmodule SheetworkWeb.WeekSerializer do
  @moduledoc """
  Shared week loading and JSON serialization used by WeekController and PlannerChannel.
  """

  alias Sheetwork.Repo
  alias Sheetwork.{Scheduling, TemplateRoutines}
  alias Sheetwork.Schema.{Week, SlotRegistry, DefaultSlotTargets}

  # ── Data loading ─────────────────────────────────────────────────────────────

  def load_week(start_date) when is_binary(start_date) do
    load_week(Date.from_iso8601!(start_date))
  end

  def load_week(%Date{} = start_date) do
    Repo.get_by!(Week, start_date: start_date)
    |> Repo.preload([
      :quote,
      reflection_prompts: [],
      week_slots: [container: [tasks: :children]],
      days: [
        :tags,
        day_tags_container: [tasks: :children],
        insertions: [container: [tasks: :children]],
        schedule: [
          routines: [container: [tasks: :children]]
        ]
      ]
    ])
  end

  def load_week_by_id(week_id) do
    Repo.get!(Week, week_id)
    |> Repo.preload([
      :quote,
      reflection_prompts: [],
      week_slots: [container: [tasks: :children]],
      days: [
        :tags,
        day_tags_container: [tasks: :children],
        insertions: [container: [tasks: :children]],
        schedule: [
          routines: [container: [tasks: :children]]
        ]
      ]
    ])
  end

  # ── Serialization ─────────────────────────────────────────────────────────────

  def week_json(week) do
    resolved_week = week |> normalize_week_with_dates() |> Scheduling.resolve_week()
    days = Enum.map(resolved_week.days, & &1.day)

    # slot_targets: per-week override takes precedence over DB default
    slot_registry = (Repo.one(SlotRegistry) || %SlotRegistry{data: %{}}).data
    default_targets = (Repo.one(DefaultSlotTargets) || %DefaultSlotTargets{data: %{}}).data
    week_overrides = get_in(week.config, ["slot_targets"]) || %{}
    slot_types = Map.merge(default_targets, week_overrides)

    {scheduled_counts, scheduled_items, untagged_items} =
      compute_scheduled_data(days, slot_types)

    appointment_items = collect_appointment_items(resolved_week.days)

    %{
      id: week.id,
      start_date: Date.to_iso8601(week.start_date),
      end_date: Date.to_iso8601(week.end_date),
      config: week.config,
      slot_registry: slot_registry,
      slot_targets: slot_types,
      quote: case week.quote do
        nil -> nil
        q -> %{text: q.text, author: q.author}
      end,
      week_slots: Enum.map(resolved_week.week_slots, &week_slot_json/1),
      days: Enum.map(resolved_week.days, &day_json/1),
      scheduled_counts: scheduled_counts,
      scheduled_items: Map.new(scheduled_items, fn {k, tasks} -> {k, Enum.map(tasks, &task_json/1)} end),
      appointment_items: Enum.map(appointment_items, fn {date, task} ->
        %{date: Date.to_iso8601(date), task: task_json(task)}
      end),
      untagged_items: Enum.map(untagged_items, &task_json/1)
    }
  end

  def day_json(%Sheetwork.Scheduling.ResolvedDay{} = rd) do
    day = rd.day
    tag_names = Enum.map(day.tags, & &1.name)

    %{
      id: day.id,
      date: Date.to_iso8601(day.date),
      day_of_week: day.day_of_week,
      tags: Enum.sort(tag_names),
      insertions: Enum.map(day.insertions, &insertion_json/1),
      resolved_routines: Enum.map(rd.routines, &routine_json/1),
      slot_order: rd.slot_order,
      agenda_items: rd.agenda_items,
      day_tags_container_id: day.day_tags_container_id,
      day_tasks: (day.day_tags_container.tasks || []) |> Enum.map(&task_json/1),
      day_offers: day.day_offers || []
    }
  end

  def insertion_json(ins) do
    %{
      id: ins.id,
      name: ins.name,
      display_name: ins.display_name,
      container_id: ins.container_id,
      tasks: (ins.tasks || []) |> Enum.map(&task_json/1)
    }
  end

  def routine_json(routine) do
    %{
      id: routine.id,
      name: routine.name,
      kind: routine.kind,
      position: routine.position,
      separator: Map.get(routine, :separator),
      only_tags: routine.only_tags,
      except_tags: routine.except_tags,
      tasks: (routine.tasks || []) |> Enum.map(&task_json/1)
    }
  end

  def week_slot_json(slot) do
    %{
      id: slot.id,
      slot_type: slot.slot_type,
      position: slot.position,
      container_id: slot.container_id,
      tasks: slot.tasks |> Enum.map(&task_json/1)
    }
  end

  def task_json(task) do
    %{
      id: task.id,
      kind: task.kind,
      text: task.text,
      order_key: task.order_key,
      important: task.important,
      appointment: task.appointment,
      core_task: task.core_task,
      highlight: task.highlight,
      satisfies: task.satisfies || [],
      applies: task.applies || [],
      requires: task.requires,
      prefers: task.prefers || [],
      short_name: task.short_name,
      slot_name: task.slot_name,
      separator: task.separator,
      only_tags: task.only_tags || [],
      except_tags: task.except_tags || [],
      container_id: task.container_id,
      children: loaded_children(task.children) |> Enum.sort_by(& &1.order_key) |> Enum.map(&task_json/1)
    }
  end

  # ── Normalization (Ecto boundary) ─────────────────────────────────────────────

  defp normalize_week_with_dates(week) do
    {days, _cache} = Enum.map_reduce(week.days, %{}, fn day, cache ->
      if has_db_routines?(day) do
        routines = Enum.map(day.schedule.routines, &with_root_tasks/1)
        schedule = day.schedule || %{routines: []}
        insertions = Enum.map(day.insertions, &with_root_tasks/1)
        day_tags_container = with_root_tasks(day.day_tags_container)
        normalized = %{day | schedule: %{schedule | routines: routines}, insertions: insertions, day_tags_container: day_tags_container}
        {normalized, cache}
      else
        {template, new_cache} = cached_load_for_date(day.date, cache)
        schedule = day.schedule || %{routines: []}
        insertions = Enum.map(day.insertions, &with_root_tasks/1)
        day_tags_container = with_root_tasks(day.day_tags_container)
        normalized = %{day | schedule: %{schedule | routines: template}, insertions: insertions, day_tags_container: day_tags_container}
        {normalized, new_cache}
      end
    end)

    week_slots = (week.week_slots || []) |> Enum.map(&with_root_tasks/1)

    %{week | days: days, week_slots: week_slots}
  end

  defp cached_load_for_date(date, cache) do
    case Map.fetch(cache, date) do
      {:ok, routines} -> {routines, cache}
      :error ->
        routines = TemplateRoutines.load_for_date(date)
        {routines, Map.put(cache, date, routines)}
    end
  end

  defp has_db_routines?(day) do
    case day.schedule do
      nil -> false
      %Ecto.Association.NotLoaded{} -> false
      schedule -> schedule.routines != []
    end
  end

  defp with_root_tasks(%{tasks: tasks} = s) when is_list(tasks) and tasks != [] do
    root = tasks |> Enum.filter(&is_nil(&1.parent_id)) |> Enum.sort_by(& &1.order_key)
    %{s | tasks: root}
  end

  defp with_root_tasks(%{container: %{tasks: tasks}} = s) when is_list(tasks) do
    root = tasks |> Enum.filter(&is_nil(&1.parent_id)) |> Enum.sort_by(& &1.order_key)
    %{s | tasks: root}
  end

  defp with_root_tasks(s), do: %{s | tasks: []}

  defp loaded_children(list) when is_list(list), do: list
  defp loaded_children(_), do: []

  # ── Helpers ───────────────────────────────────────────────────────────────────

  defp collect_appointment_items(resolved_days) do
    Enum.flat_map(resolved_days, fn rd ->
      items =
        Enum.flat_map(rd.routines, fn routine ->
          (routine.tasks || []) |> Enum.filter(& &1.appointment)
        end)

      Enum.map(items, &{rd.day.date, &1})
    end)
  end

  defp compute_scheduled_data(days, slot_types) do
    all_tasks =
      Enum.flat_map(days, fn day ->
        Enum.flat_map(day.insertions, &(&1.tasks || []))
      end)

    slot_tasks_map =
      Map.new(slot_types, fn {name, cfg} ->
        tags = cfg["tags"] || []
        matched =
          if tags == [] do
            []
          else
            Enum.filter(all_tasks, fn task ->
              Enum.any?(tags, &(&1 in (task.satisfies || [])))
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
          Enum.filter(ins.tasks || [], fn task ->
            not task.appointment and
              not Enum.any?(task.satisfies || [], &MapSet.member?(slot_tag_names, &1))
          end)
        end)
      end)

    {counts, slot_tasks_map, untagged_items}
  end
end
