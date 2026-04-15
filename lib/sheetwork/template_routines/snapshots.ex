defmodule Sheetwork.TemplateRoutines.Snapshots do
  @moduledoc """
  Manages routine template snapshots.

  A snapshot records the full template state at a given date (`valid_from`).
  When rendering a past day, we look up the most recent snapshot whose
  `valid_from <= day.date` and deserialize it back into `%Routine{}` structs.
  """

  import Ecto.Query

  alias Sheetwork.Repo
  alias Sheetwork.Schema.{RoutineTemplate, RoutineTemplateSnapshot}
  alias Sheetwork.Schema.{Routine, Task}
  alias Sheetwork.TemplateRoutines

  @doc """
  Upsert today's template as a snapshot for `user_id`. If a snapshot for today already exists,
  replace it. Called after every template mutation.
  """
  def upsert_today_snapshot(user_id) do
    upsert_snapshot_for_date(user_id, Date.utc_today() |> Date.add(1))
  end

  @doc """
  Upsert the current live template as a snapshot for the given date.
  Used for backfilling / seeding baseline snapshots.
  """
  def upsert_snapshot_for_date(user_id, %Date{} = date) do
    template = Repo.get_by!(RoutineTemplate, user_id: user_id)
    routines_json = TemplateRoutines.load(user_id) |> serialize_for_snapshot()
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    %RoutineTemplateSnapshot{}
    |> RoutineTemplateSnapshot.changeset(%{
      routine_template_id: template.id,
      valid_from: date,
      snapshot: routines_json
    })
    |> Repo.insert(
      on_conflict: [set: [snapshot: routines_json, updated_at: now]],
      conflict_target: [:routine_template_id, :valid_from]
    )
  end

  @doc """
  Seed a baseline snapshot at `valid_from = ~D[2020-01-01]` using the current
  live template, only if no snapshot already covers that date.
  """
  def seed_baseline(user_id) do
    template = Repo.get_by(RoutineTemplate, user_id: user_id)
    if is_nil(template) do
      :no_template
    else
      baseline_date = ~D[2020-01-01]
      existing =
        from(s in RoutineTemplateSnapshot,
          where: s.routine_template_id == ^template.id and s.valid_from <= ^baseline_date
        )
        |> Repo.one()
      if is_nil(existing), do: upsert_snapshot_for_date(user_id, baseline_date), else: :already_seeded
    end
  end

  @doc """
  Load the snapshot effective on `date` for `user_id` (most recent `valid_from <= date`).
  Returns a list of `%Routine{}` structs, or `nil` if no snapshot exists.
  """
  def load_for_date(user_id, %Date{} = date) do
    template = Repo.get_by(RoutineTemplate, user_id: user_id)

    if is_nil(template) do
      nil
    else
      row =
        from(s in RoutineTemplateSnapshot,
          where: s.routine_template_id == ^template.id and s.valid_from <= ^date,
          order_by: [desc: s.valid_from],
          limit: 1
        )
        |> Repo.one()

      case row do
        nil -> nil
        snap -> deserialize_snapshot(snap.snapshot)
      end
    end
  end

  # ── Serialization ─────────────────────────────────────────────────────────────

  @doc false
  def serialize_for_snapshot(routines) do
    Enum.map(routines, &serialize_routine/1)
  end

  defp serialize_routine(%Routine{} = routine) do
    %{
      "id" => routine.id,
      "name" => routine.name,
      "kind" => Atom.to_string(routine.kind),
      "position" => routine.position,
      "only_tags" => routine.only_tags || [],
      "except_tags" => routine.except_tags || [],
      "highlight" => routine.highlight || false,
      "important" => routine.important || false,
      "column" => routine.col_num,
      "tasks" => Enum.map(routine.tasks || [], &serialize_task/1)
    }
  end

  defp serialize_task(%Task{} = task) do
    slot_name = case task do
      %{slot_track: %{name: name}} when is_binary(name) -> name
      _ -> task.slot_name
    end

    base = %{
      "id" => task.id,
      "kind" => Atom.to_string(task.kind),
      "text" => task.text,
      "order_key" => task.order_key,
      "important" => task.important,
      "appointment" => task.appointment,
      "core_task" => task.core_task,
      "highlight" => task.highlight,
      "hide_when_empty" => task.hide_when_empty,
      "only_tags" => task.only_tags || [],
      "except_tags" => task.except_tags || [],
      "only_insert" => task.only_insert || [],
      "satisfies" => task.satisfies || [],
      "applies" => task.applies || [],
      "requires" => task.requires,
      "short_name" => task.short_name,
      "slot_name" => slot_name
    }

    children = loaded_children(task.children)
    if children == [] do
      base
    else
      Map.put(base, "children", Enum.map(children, &serialize_task/1))
    end
  end

  defp loaded_children(list) when is_list(list), do: list
  defp loaded_children(_), do: []

  # ── Deserialization ────────────────────────────────────────────────────────────

  defp deserialize_snapshot(snapshot) when is_list(snapshot) do
    snapshot
    |> Enum.with_index()
    |> Enum.map(fn {routine_map, i} -> deserialize_routine(routine_map, i) end)
  end

  defp deserialize_routine(m, index) do
    kind = parse_kind(m["kind"], [:routine, :hint_block, :delimiter, :core_habits], :routine)

    %Routine{
      id: m["id"],
      name: m["name"],
      kind: kind,
      position: m["position"] || index,
      only_tags: m["only_tags"] || [],
      except_tags: m["except_tags"] || [],
      highlight: m["highlight"] || false,
      important: m["important"] || false,
      col_num: m["column"],
      tasks: Enum.map(m["tasks"] || [], &deserialize_task/1)
    }
  end

  defp deserialize_task(m) do
    kind = parse_kind(m["kind"], [:item, :hint, :separator, :spacer, :slot, :routine, :hint_block, :delimiter, :core_habits], :item)
    children = Enum.map(m["children"] || [], &deserialize_task/1)

    %Task{
      id: m["id"],
      kind: kind,
      text: m["text"],
      order_key: m["order_key"] || "000001",
      important: m["important"] || false,
      appointment: m["appointment"] || false,
      core_task: m["core_task"] || false,
      highlight: m["highlight"] || false,
      hide_when_empty: m["hide_when_empty"] || false,
      only_tags: m["only_tags"] || [],
      except_tags: m["except_tags"] || [],
      only_insert: m["only_insert"] || [],
      satisfies: m["satisfies"] || [],
      applies: m["applies"] || [],
      requires: m["requires"],
      short_name: m["short_name"],
      slot_name: m["slot_name"],
      children: children
    }
  end

  defp parse_kind(str, valid_atoms, default) do
    try do
      atom = String.to_existing_atom(str || "")
      if atom in valid_atoms, do: atom, else: default
    rescue
      _ -> default
    end
  end
end
