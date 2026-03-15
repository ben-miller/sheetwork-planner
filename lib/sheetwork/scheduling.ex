defmodule Sheetwork.Scheduling.ResolvedWeek do
  @moduledoc "Resolved week: days sorted by date, week_slots sorted by position."
  defstruct [:week, :days, :week_slots, :core_habits]
end

defmodule Sheetwork.Scheduling.ResolvedDay do
  @moduledoc """
  Resolved day: routines filtered by tags + sorted, slot tasks expanded,
  agenda items and slot order pre-computed.
  """
  defstruct [:day, :tag_set, :routines, :agenda_items, :slot_order, :reflection_items]
end

defmodule Sheetwork.Scheduling do
  @moduledoc """
  Pure scheduling resolution. No Repo, no Ecto.Query.

  Takes already-loaded structs, returns `%ResolvedWeek{}` / `%ResolvedDay{}`.
  Fixes two ordering bugs when called from Builder/Serializer:
    - Days are sorted by date (Builder was missing this sort)
    - Routines are sorted by position (Serializer had it; Builder did not)
  """

  alias Sheetwork.Scheduling.{ResolvedWeek, ResolvedDay}
  alias Sheetwork.Schema.{Week, Day, Task}

  # ── Public API ───────────────────────────────────────────────────────────────

  @doc """
  Resolve a `%Week{}` into a `%ResolvedWeek{}`.

  Sorts days by date (fixes PDF column ordering bug). Sorts week_slots by
  position and their tasks by order_key. Extracts core_habits from first day.
  """
  def resolve_week(%Week{} = week) do
    reflection_prompts =
      case week.reflection_prompts do
        %Ecto.Association.NotLoaded{} -> []
        list when is_list(list) -> list
        _ -> []
      end

    sorted_days = Enum.sort_by(week.days, & &1.date)

    days = Enum.map(sorted_days, &resolve_day(&1, reflection_prompts))

    week_slots =
      (week.week_slots || [])
      |> Enum.sort_by(& &1.position)
      |> Enum.map(fn slot ->
        %{slot | tasks: source_tasks(slot)}
      end)

    core_habits = extract_core_habits(sorted_days)

    %ResolvedWeek{
      week: week,
      days: days,
      week_slots: week_slots,
      core_habits: core_habits
    }
  end

  @doc """
  Resolve a `%Day{}` into a `%ResolvedDay{}`.

  - Builds day_tag_set from day.tags
  - Sorts routines by position (fixes task ordering bug), filters by tags
  - Skips "Core Habits" and "Reflection" routines
  - For each routine: filters tasks by tags + only_insert, expands :slot tasks
  - Pre-computes agenda_items and slot_order from pre-expansion raw tasks
  - Filters reflection_prompts by day tags
  """
  def resolve_day(%Day{} = day, reflection_prompts \\ []) do
    day_tag_set = MapSet.new(day.tags, & &1.name)

    filtered_routines =
      day.schedule.routines
      |> Enum.sort_by(& &1.position)
      |> Enum.reject(&(&1.name in ["Core Habits", "Reflection"]))
      |> Enum.filter(&matches_tags?(&1, day_tag_set))

    # Compute agenda_items and slot_order from unfiltered-by-only_insert raw tasks
    # (only_insert doesn't affect agenda visibility — a slot task shows in the agenda
    # whenever the insertion exists, regardless of whether other items pass only_insert).
    {agenda_items, slot_order} =
      Enum.flat_map(filtered_routines, fn routine ->
        source_tasks(routine) |> Enum.filter(&matches_tags?(&1, day_tag_set))
      end)
      |> Enum.reduce({[], []}, fn task, {agenda_acc, slots_acc} ->
        {agenda_acc ++ compute_agenda_item(task, day.insertions),
         slots_acc ++ collect_slot_names(task)}
      end)

    # Expand routines: filter by only_insert, expand :slot tasks
    resolved_routines =
      Enum.map(filtered_routines, fn routine ->
        tasks =
          source_tasks(routine)
          |> Enum.filter(&matches_tags?(&1, day_tag_set))
          |> Enum.filter(&matches_only_insert?(&1, day.insertions))
          |> Enum.flat_map(&expand_slot_task(&1, day.insertions))

        %{routine | tasks: tasks}
      end)

    reflection_items =
      reflection_prompts
      |> Enum.filter(&matches_tags?(&1, day_tag_set))
      |> Enum.map(& &1.text)

    %ResolvedDay{
      day: day,
      tag_set: day_tag_set,
      routines: resolved_routines,
      agenda_items: agenda_items,
      slot_order: slot_order,
      reflection_items: reflection_items
    }
  end

  # ── Private: task list accessors ─────────────────────────────────────────────

  # Returns root tasks for any container-like struct — works for both the virtual
  # :tasks field (in-memory/Importer path) and the preloaded container.tasks (DB path).
  def source_tasks(%{tasks: tasks}) when is_list(tasks) and tasks != [],
    do: tasks |> Enum.filter(&is_nil(&1.parent_id)) |> Enum.sort_by(& &1.order_key)

  def source_tasks(%{container: %{tasks: tasks}}) when is_list(tasks),
    do: tasks |> Enum.filter(&is_nil(&1.parent_id)) |> Enum.sort_by(& &1.order_key)

  def source_tasks(_), do: []

  defp root_tasks(tasks),
    do: tasks |> Enum.filter(&is_nil(&1.parent_id)) |> Enum.sort_by(& &1.order_key)

  defp sorted_tasks(tasks), do: Enum.sort_by(tasks, & &1.order_key)

  # Safe children accessor — `has_many :children` defaults to NotLoaded on new structs.
  def loaded_children(%Ecto.Association.NotLoaded{}), do: []
  def loaded_children(list) when is_list(list), do: list
  def loaded_children(_), do: []

  # ── Private: tag matching ─────────────────────────────────────────────────────

  def matches_tags?(item, day_tag_set) do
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

  # ── Private: only_insert matching ────────────────────────────────────────────

  defp matches_only_insert?(%Task{only_insert: []}, _insertions), do: true

  defp matches_only_insert?(%Task{only_insert: names}, insertions) do
    Enum.any?(names, fn name ->
      Enum.any?(insertions, &(&1.name == name and source_tasks(&1) != []))
    end)
  end

  defp matches_only_insert?(_, _), do: true

  # ── Private: slot expansion ───────────────────────────────────────────────────

  # Expand a :slot task into insertion tasks (Task structs, children preserved).
  # Non-slot tasks pass through unchanged.
  defp expand_slot_task(%Task{kind: :slot} = item, insertions) do
    case Enum.find(insertions, &(&1.name == item.slot_name)) do
      nil ->
        []

      ins ->
        ins_tasks = source_tasks(ins)

        items =
          Enum.map(ins_tasks, fn t ->
            %{t | important: item.important or t.important, only_tags: [], except_tags: []}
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

  defp expand_slot_task(task, _insertions), do: [task]

  # ── Private: agenda + slot order ─────────────────────────────────────────────

  # Produces [%{text: t, bold: b}] from a single task (pre-tag-filtering).
  defp compute_agenda_item(%Task{kind: :slot} = item, insertions) do
    case Enum.find(insertions, &(&1.name == item.slot_name)) do
      nil ->
        []

      ins ->
        source_tasks(ins)
        |> Enum.map(fn t ->
          %{text: t.text, bold: t.appointment or t.core_task or t.highlight}
        end)
    end
  end

  defp compute_agenda_item(%Task{kind: :item} = item, insertions) do
    if item.appointment or item.core_task or item.highlight do
      children = loaded_children(item.children)
      child_items = Enum.flat_map(children, &compute_agenda_item(&1, insertions))
      [%{text: item.text, bold: true}] ++ child_items
    else
      []
    end
  end

  defp compute_agenda_item(_, _), do: []

  defp collect_slot_names(%Task{kind: :slot} = item), do: [item.slot_name]

  defp collect_slot_names(%Task{kind: :item} = item) do
    item |> loaded_children_field() |> Enum.flat_map(&collect_slot_names/1)
  end

  defp collect_slot_names(_), do: []

  defp loaded_children_field(%{children: children}), do: loaded_children(children)
  defp loaded_children_field(_), do: []

  # ── Private: core habits ──────────────────────────────────────────────────────

  defp extract_core_habits([]), do: []

  defp extract_core_habits([first_day | _]) do
    routine = Enum.find(first_day.schedule.routines, &(&1.name == "Core Habits"))

    case routine do
      nil -> []
      r -> r |> source_tasks() |> root_tasks() |> sorted_tasks()
    end
  end
end
