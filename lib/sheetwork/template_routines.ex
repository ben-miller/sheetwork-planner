defmodule Sheetwork.TemplateRoutines do
  @moduledoc """
  Loads the global routine template from the DB and adapts the routine-tasks
  into %Routine{} structs for use by Scheduling.

  Both Doc.Builder and WeekSerializer call `load/0` when normalizing a week.
  Days that have no DailySchedule routines receive these template routines instead.
  """

  import Ecto.Query

  alias Sheetwork.Repo
  alias Sheetwork.Schema.{RoutineTemplate, Routine, SlotTrack, Task}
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
        template = Repo.preload(template, container: [tasks: [children: [:slot_track, children: :slot_track]]])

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
  Return all `%SlotTrack{}` records referenced by `:slot` tasks within the
  template routines. Used by the Importer to pre-create insertion containers
  for each day (scope=day) or week (scope=week).
  """
  def slot_tracks do
    case Repo.one(RoutineTemplate) do
      nil ->
        []

      template ->
        template = Repo.preload(template, container: [tasks: [children: [:children, :slot_track]]])

        slot_track_ids =
          template.container.tasks
          |> Enum.filter(&is_nil(&1.parent_id))
          |> Enum.flat_map(fn rt -> loaded_children(rt.children) end)
          |> Enum.flat_map(&collect_slot_track_ids/1)
          |> Enum.uniq()

        if slot_track_ids == [] do
          []
        else
          Repo.all(from st in SlotTrack, where: st.id in ^slot_track_ids)
        end
    end
  end

  @doc """
  Legacy: return slot names as strings. Used by older code paths.
  """
  def slot_names do
    slot_tracks() |> Enum.map(& &1.name)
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
      highlight:   task.highlight || false,
      important:   task.important || false,
      new_column:  task.new_column || false,
      tasks:       children
    }
  end

  defp loaded_children(list) when is_list(list), do: list
  defp loaded_children(_), do: []

  defp collect_slot_track_ids(%Task{kind: :slot, slot_track_id: id}) when not is_nil(id), do: [id]
  defp collect_slot_track_ids(%Task{kind: :item, children: children}) when is_list(children) do
    Enum.flat_map(children, &collect_slot_track_ids/1)
  end
  defp collect_slot_track_ids(_), do: []
end
