defmodule Sheetwork.Scheduling.ResolvedWeek do
  @moduledoc "Resolved week: days sorted by date, week_slots sorted by position."
  defstruct [:week, :days, :week_slots, :core_habits]
end

defmodule Sheetwork.Scheduling.ResolvedDay do
  @moduledoc """
  Resolved day: routines filtered by tags + sorted, slot tasks expanded,
  agenda items and slot order pre-computed.
  """
  defstruct [:day, :tag_set, :routines, :agenda_items, :slot_order, :full_slot_order, :reflection_items, :hidden_gating_tags]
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

  @day_abbrevs ~w[mon tue wed thu fri sat sun]

  # ── Public API ───────────────────────────────────────────────────────────────

  @doc """
  Resolve a `%Week{}` into a `%ResolvedWeek{}`.

  Expects a normalized week (all tasks pre-loaded into flat `tasks` lists —
  see `normalize_week/1` in Builder / WeekSerializer).

  Sorts days by date (fixes PDF column ordering bug). Sorts week_slots by
  position. Extracts core_habits from first day.
  """
  def resolve_week(%Week{} = week) do
    sorted_days = Enum.sort_by(week.days, & Date.to_erl(&1.date))

    days = Enum.map(sorted_days, &resolve_day(&1, week.reflection_prompts || []))

    week_slots = Enum.sort_by(week.week_slot_containers || [], & &1.position)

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

  - Builds day_tag_set from day.context_tags + implicit day-of-week tags (derived from day.day_of_week)
  - Sorts routines by position (fixes task ordering bug), filters by tags
  - Skips "Core Habits" routine
  - For each routine: filters tasks by tags + only_insert, expands :slot tasks
  - Pre-computes agenda_items and slot_order from pre-expansion raw tasks
  - Filters reflection_prompts by day tags
  """
  def resolve_day(%Day{} = day, reflection_prompts \\ []) do
    applied_tags =
      ((day.insertion_containers |> Enum.flat_map(&source_tasks/1)) ++ source_tasks(day.day_tags_container))
      |> Enum.flat_map(& &1.applies)
      |> MapSet.new()

    implicit_tags = MapSet.new(implicit_dow_tags(day.day_of_week))
    registry_tags = case day.day_tags do
      list when is_list(list) -> MapSet.new(list, & &1.name)
      _ -> MapSet.new()
    end
    day_tag_set = day.context_tags |> MapSet.new(& &1.name) |> MapSet.union(applied_tags) |> MapSet.union(implicit_tags) |> MapSet.union(registry_tags)

    filtered_routines =
      day.schedule.routines
      |> Enum.sort_by(& &1.position)
      |> Enum.reject(&(&1.kind == :core_habits))
      |> Enum.filter(&matches_tags?(&1, day_tag_set))

    tag_filtered_tasks =
      Enum.flat_map(filtered_routines, fn routine ->
        source_tasks(routine) |> Enum.filter(&matches_tags?(&1, day_tag_set))
      end)

    # slot_order: tag-filtered slots in template order
    slot_order = Enum.flat_map(tag_filtered_tasks, &collect_slot_names(&1, day_tag_set))

    # full_slot_order: all slots from ALL routines (no tag filtering at routine OR task level)
    # so that slots with content remain visible (as hidden/red) even when their tag is removed.
    all_routines =
      day.schedule.routines
      |> Enum.sort_by(& &1.position)
      |> Enum.reject(&(&1.kind == :core_habits))

    full_slot_order =
      Enum.flat_map(all_routines, &source_tasks/1)
      |> Enum.flat_map(&collect_all_slot_names/1)
      |> Enum.uniq()

    # agenda_items: only_insert gates visibility — don't show unless insertion has items.
    # Routines with highlight/important also contribute their name as an agenda entry.
    routine_header_items =
      Enum.flat_map(filtered_routines, fn routine ->
        if routine.highlight || routine.important do
          routine_tasks = source_tasks(routine) |> Enum.filter(&matches_tags?(&1, day_tag_set))
          if routine_tasks != [] do
            [%{text: routine.name, bold: true}]
          else
            []
          end
        else
          []
        end
      end)

    task_agenda_items =
      tag_filtered_tasks
      |> Enum.filter(&matches_only_insert?(&1, day.insertion_containers))
      |> Enum.flat_map(&compute_agenda_item(&1, day.insertion_containers))

    agenda_items = routine_header_items ++ task_agenda_items

    # Expand routines: filter by only_insert, expand :slot tasks
    resolved_routines =
      Enum.map(filtered_routines, fn routine ->
        tasks =
          source_tasks(routine)
          |> Enum.filter(
            &(matches_tags?(&1, day_tag_set) and matches_only_insert?(&1, day.insertion_containers))
          )
          |> Enum.flat_map(&expand_slot_task(&1, day.insertion_containers))

        %{routine | tasks: tasks}
      end)

    reflection_items =
      reflection_prompts
      |> Enum.filter(&matches_tags?(&1, day_tag_set))
      |> Enum.map(& &1.text)

    # Tags that are active and gate template tasks, but none of those tasks made it
    # through tag filtering (e.g. because the parent routine requires an additional tag).
    all_gating_tags =
      all_routines |> Enum.flat_map(&source_tasks/1) |> Enum.flat_map(& &1.only_tags) |> MapSet.new()

    visible_gating_tags =
      tag_filtered_tasks |> Enum.flat_map(& &1.only_tags) |> MapSet.new()

    hidden_gating_tags =
      day_tag_set
      |> Enum.filter(&(MapSet.member?(all_gating_tags, &1) and not MapSet.member?(visible_gating_tags, &1)))

    %ResolvedDay{
      day: day,
      tag_set: day_tag_set,
      routines: resolved_routines,
      agenda_items: agenda_items,
      slot_order: slot_order,
      full_slot_order: full_slot_order,
      reflection_items: reflection_items,
      hidden_gating_tags: hidden_gating_tags
    }
  end

  # ── Private: task list accessors ─────────────────────────────────────────────

  # Returns tasks for a routine/insertion/slot, sorted by order_key.
  # Callers normalize container.tasks into the tasks field before entering Scheduling.
  defp source_tasks(%{tasks: tasks}) when is_list(tasks), do: Enum.sort_by(tasks, & &1.order_key)
  defp source_tasks(_), do: []

  # Safe children accessor for task.children (may be unset on synthetic Task structs).
  defp loaded_children(list) when is_list(list), do: list
  defp loaded_children(_), do: []

  # ── Private: tag matching ─────────────────────────────────────────────────────

  @doc "Return true if the item's `only_tags`/`except_tags` constraints are satisfied by the given day tag set."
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

  defp matches_only_insert?(%Task{only_insert: []}, _insertion_containers), do: true

  # only_insert contains slot names (strings); match against slot_track.name on container.
  defp matches_only_insert?(%Task{only_insert: names}, insertion_containers) do
    Enum.any?(names, fn name ->
      Enum.any?(insertion_containers, fn c ->
        slot_track_name(c) == name and source_tasks(c) != []
      end)
    end)
  end

  defp matches_only_insert?(_, _), do: true

  # ── Private: slot expansion ───────────────────────────────────────────────────

  # Find the insertion container for a slot task.
  # Primary match: by slot_track_id (DB-backed tasks).
  # Fallback: by slot_track.name == slot_name (snapshot/template path where slot_track_id is nil).
  defp find_insertion(insertion_containers, item) do
    if is_nil(item.slot_track_id) do
      Enum.find(insertion_containers, &(slot_track_name(&1) == item.slot_name))
    else
      Enum.find(insertion_containers, &(&1.slot_track_id == item.slot_track_id))
    end
  end

  # :slot → always inline; important flag propagates to inserted tasks.
  defp expand_slot_task(%Task{kind: :slot} = item, insertion_containers) do
    case find_insertion(insertion_containers, item) do
      nil -> []
      ins ->
        Enum.map(source_tasks(ins), fn t ->
          %{t | important: item.important or t.important, only_tags: [], except_tags: []}
        end)
    end
  end

  # :item with children → recurse; hide_when_empty: true drops item only when all children expand to empty.
  defp expand_slot_task(%Task{kind: :item} = item, insertion_containers) do
    children = item |> loaded_children_field() |> Enum.flat_map(&expand_slot_task(&1, insertion_containers))

    if item.hide_when_empty and children == [] do
      []
    else
      [%{item | children: children}]
    end
  end

  defp expand_slot_task(task, _insertions), do: [task]

  # ── Private: agenda + slot order ─────────────────────────────────────────────

  # Produces [%{text: t, bold: b}] from a single task (pre-tag-filtering).
  defp compute_agenda_item(%Task{kind: :slot} = item, insertion_containers) do
    case find_insertion(insertion_containers, item) do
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
    children = loaded_children(item.children)
    child_items = Enum.flat_map(children, &compute_agenda_item(&1, insertions))

    if item.appointment or item.core_task or item.highlight do
      [%{text: item.text, bold: true}] ++ child_items
    else
      child_items
    end
  end

  defp compute_agenda_item(_, _), do: []

  defp collect_slot_names(%Task{kind: :slot} = item, _day_tag_set) do
    # Return the slot_track name if available; fall back to slot_name virtual field.
    case item do
      %{slot_track: %{name: name}} when not is_nil(name) -> [name]
      %{slot_name: name} when is_binary(name) -> [name]
      _ -> []
    end
  end

  defp collect_slot_names(%Task{kind: :item} = item, day_tag_set) do
    item
    |> loaded_children_field()
    |> Enum.filter(&matches_tags?(&1, day_tag_set))
    |> Enum.flat_map(&collect_slot_names(&1, day_tag_set))
  end

  defp collect_slot_names(_, _), do: []

  defp collect_all_slot_names(%Task{kind: :slot} = item) do
    case item do
      %{slot_track: %{name: name}} when not is_nil(name) -> [name]
      %{slot_name: name} when is_binary(name) -> [name]
      _ -> []
    end
  end

  defp collect_all_slot_names(%Task{kind: :item} = item) do
    item |> loaded_children_field() |> Enum.flat_map(&collect_all_slot_names/1)
  end

  defp collect_all_slot_names(_), do: []

  defp loaded_children_field(%{children: children}), do: loaded_children(children)
  defp loaded_children_field(_), do: []

  # ── Private: implicit day-of-week tags ───────────────────────────────────────

  defp implicit_dow_tags(day_of_week) do
    [Enum.at(@day_abbrevs, day_of_week - 1), if(day_of_week >= 6, do: "weekend", else: "weekday")]
  end

  # ── Private: slot track accessors ────────────────────────────────────────────

  # Name of a slot container (via preloaded slot_track).
  defp slot_track_name(%{slot_track: %{name: name}}) when is_binary(name), do: name
  defp slot_track_name(_), do: nil

  # Display name of a slot container (via preloaded slot_track).

  # ── Private: core habits ──────────────────────────────────────────────────────

  defp extract_core_habits([]), do: []

  defp extract_core_habits([first_day | _]) do
    routine = Enum.find(first_day.schedule.routines, &(&1.kind == :core_habits))

    case routine do
      nil -> []
      r -> source_tasks(r)
    end
  end
end
