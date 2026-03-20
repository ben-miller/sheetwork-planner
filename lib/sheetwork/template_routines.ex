defmodule Sheetwork.TemplateRoutines do
  @moduledoc """
  Loads the global routine template from the DB and adapts the routine-tasks
  into %Routine{} structs for use by Scheduling.

  Both Doc.Builder and WeekSerializer call `load/0` when normalizing a week.
  Days that have no DailySchedule routines receive these template routines instead.
  """

  alias Sheetwork.Repo
  alias Sheetwork.Schema.{RoutineTemplate, Routine}
  alias Sheetwork.TemplateRoutines.Snapshots

  @doc """
  Load the template and return a sorted list of `%Routine{}` structs.
  Returns `[]` if no template has been seeded yet.
  """
  def load do
    case Repo.one(RoutineTemplate) do
      nil ->
        []

      template ->
        template = Repo.preload(template, container: [tasks: [children: :children]])

        template.container.tasks
        |> Enum.filter(&is_nil(&1.parent_id))
        |> Enum.sort_by(& &1.order_key)
        |> Enum.with_index()
        |> Enum.map(fn {task, i} -> adapt(task, i) end)
    end
  end

  @doc """
  Load the routine template effective on `date`.

  Past dates use the most recent snapshot whose `valid_from <= date`.
  If no snapshot exists for a past date, falls back to `load/0` (backward compat).
  Today and future dates always use the live template.
  """
  def load_for_date(%Date{} = date) do
    if Date.compare(date, Date.utc_today()) == :lt do
      case Snapshots.load_for_date(date) do
        nil -> load()
        routines -> routines
      end
    else
      load()
    end
  end

  @doc """
  Return all slot names referenced by `:slot` tasks within the template routines.
  Used by the Importer to pre-create Insertion records for each day.
  """
  def slot_names do
    case Repo.one(RoutineTemplate) do
      nil ->
        []

      template ->
        template = Repo.preload(template, container: [tasks: [children: :children]])

        template.container.tasks
        |> Enum.filter(&is_nil(&1.parent_id))
        |> Enum.flat_map(fn rt -> loaded_children(rt.children) end)
        |> Enum.flat_map(&collect_slot_names/1)
        |> Enum.uniq()
    end
  end

  # Adapt a Task (kind: :routine | :hint_block) into a %Routine{} struct so
  # the scheduling pipeline can work with it without changes.
  defp adapt(task, position) do
    children =
      loaded_children(task.children)
      |> Enum.sort_by(& &1.order_key)

    %Routine{
      id:          task.id,
      name:        task.text,
      kind:        task.kind,
      position:    position,
      only_tags:   task.only_tags,
      except_tags: task.except_tags,
      separator:   task.separator,
      tasks:       children
    }
  end

  defp loaded_children(list) when is_list(list), do: list
  defp loaded_children(_), do: []

  defp collect_slot_names(%{kind: :slot, slot_name: name}) when is_binary(name), do: [name]
  defp collect_slot_names(%{kind: :item, children: children}) when is_list(children) do
    Enum.flat_map(children, &collect_slot_names/1)
  end
  defp collect_slot_names(_), do: []
end
