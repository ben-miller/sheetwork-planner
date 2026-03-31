defmodule Sheetwork.TemplateRoutinesTest do
  use Sheetwork.DataCase, async: false

  alias Sheetwork.Repo
  alias Sheetwork.Schema.Task
  alias Sheetwork.Schema.{Container, Task, SlotTrack, RoutineTemplate, RoutineTemplateSnapshot}
  alias Sheetwork.TemplateRoutines
  alias Sheetwork.TemplateRoutines.Snapshots


  defp seed_template_with_routine(name) do
    {:ok, container} = Repo.insert(%Container{kind: "routine_template"})
    Repo.delete_all(RoutineTemplate)
    {:ok, _} = Repo.insert(%RoutineTemplate{container_id: container.id})
    Repo.insert!(%Task{
      kind: :routine, text: name, container_id: container.id,
      order_key: Task.order_key(1), only_tags: [], except_tags: [], only_insert: []
    })
    container
  end

  defp insert_snapshot(valid_from, routines_json) do
    Repo.insert!(%RoutineTemplateSnapshot{
      valid_from: valid_from,
      snapshot: routines_json,
    })
  end

  # ── build_daily_routine/2 ────────────────────────────────────────────────────

  describe "build_daily_routine/2" do
    test "core_habits map produces kind: :core_habits routine" do
      r = %{"core_habits" => "Core Habits", "items" => ["Meditate", "Run"]}
      routine = TemplateRoutines.build_daily_routine(r, %{})
      assert routine.kind == :core_habits
      assert routine.name == "Core Habits"
      assert length(routine.tasks) == 2
    end
  end

  # ── load_for_date/1 ─────────────────────────────────────────────────────────

  describe "TemplateRoutines.load_for_date/1" do
    test "today uses live template, not a snapshot" do
      Repo.delete_all(RoutineTemplateSnapshot)
      seed_template_with_routine("Live Routine")

      # Snapshot for today exists but should be ignored
      today = Date.utc_today()
      insert_snapshot(today, [%{"id" => 0, "name" => "Stale Snapshot Routine", "kind" => "routine", "tasks" => [], "position" => 0, "only_tags" => [], "except_tags" => [], "separator" => nil}])

      routines = TemplateRoutines.load_for_date(today)
      names = Enum.map(routines, & &1.name)
      assert "Live Routine" in names
      refute "Stale Snapshot Routine" in names
    end

    test "future date uses live template" do
      Repo.delete_all(RoutineTemplateSnapshot)
      seed_template_with_routine("Live Routine")

      routines = TemplateRoutines.load_for_date(Date.add(Date.utc_today(), 1))
      assert Enum.any?(routines, &(&1.name == "Live Routine"))
    end

    test "past date uses most recent snapshot with valid_from <= date" do
      Repo.delete_all(RoutineTemplateSnapshot)
      seed_template_with_routine("Live Routine")

      yesterday = Date.add(Date.utc_today(), -1)
      insert_snapshot(yesterday, [%{"id" => 0, "name" => "Yesterday's Routine", "kind" => "routine", "tasks" => [], "position" => 0, "only_tags" => [], "except_tags" => [], "separator" => nil}])

      routines = TemplateRoutines.load_for_date(yesterday)
      assert Enum.any?(routines, &(&1.name == "Yesterday's Routine"))
      refute Enum.any?(routines, &(&1.name == "Live Routine"))
    end

    test "past date with no snapshot falls back to live template" do
      Repo.delete_all(RoutineTemplateSnapshot)
      seed_template_with_routine("Live Routine")

      routines = TemplateRoutines.load_for_date(Date.add(Date.utc_today(), -1))
      assert Enum.any?(routines, &(&1.name == "Live Routine"))
    end
  end

  # ── Snapshots.upsert_today_snapshot/0 ────────────────────────────────────────

  describe "Snapshots serialization" do
    test "slot_name is preserved in snapshot for :slot tasks" do
      Repo.delete_all(RoutineTemplateSnapshot)
      Repo.delete_all(SlotTrack)

      track = Repo.insert!(%SlotTrack{name: "morning_tasks", display_name: "Morning Tasks", scope: "day", offers: []})

      rt_container = Repo.insert!(%Container{kind: "routine_template"})
      Repo.delete_all(RoutineTemplate)
      Repo.insert!(%RoutineTemplate{container_id: rt_container.id})

      routine_task = Repo.insert!(%Task{
        kind: :routine, text: "Morning", container_id: rt_container.id,
        order_key: Task.order_key(1), only_tags: [], except_tags: [], only_insert: []
      })
      Repo.insert!(%Task{
        kind: :slot, text: nil, container_id: rt_container.id, parent_id: routine_task.id,
        slot_track_id: track.id,
        order_key: Task.order_key(1), only_tags: [], except_tags: [], only_insert: []
      })

      yesterday = Date.add(Date.utc_today(), -1)
      Snapshots.upsert_snapshot_for_date(yesterday)

      routines = TemplateRoutines.load_for_date(yesterday)
      slot_tasks = Enum.flat_map(routines, & &1.tasks) |> Enum.filter(&(&1.kind == :slot))
      assert Enum.any?(slot_tasks, &(&1.slot_name == "morning_tasks")),
        "slot_name should be serialized from slot_track.name, got: #{inspect(Enum.map(slot_tasks, & &1.slot_name))}"
    end

    test "slot_name round-trips through snapshot so past days show correct slot_order" do
      Repo.delete_all(RoutineTemplateSnapshot)
      Repo.delete_all(SlotTrack)

      track = Repo.insert!(%SlotTrack{name: "evening_tasks", display_name: "Evening Tasks", scope: "day", offers: []})

      rt_container = Repo.insert!(%Container{kind: "routine_template"})
      Repo.delete_all(RoutineTemplate)
      Repo.insert!(%RoutineTemplate{container_id: rt_container.id})

      routine_task = Repo.insert!(%Task{
        kind: :routine, text: "Evening", container_id: rt_container.id,
        order_key: Task.order_key(1), only_tags: [], except_tags: [], only_insert: []
      })
      Repo.insert!(%Task{
        kind: :slot, text: nil, container_id: rt_container.id, parent_id: routine_task.id,
        slot_track_id: track.id,
        order_key: Task.order_key(1), only_tags: [], except_tags: [], only_insert: []
      })

      yesterday = Date.add(Date.utc_today(), -1)
      Snapshots.upsert_snapshot_for_date(yesterday)

      # Simulate what Scheduling.resolve_day uses: collect_slot_names from deserialized routines
      routines = TemplateRoutines.load_for_date(yesterday)
      slot_names =
        Enum.flat_map(routines, & &1.tasks)
        |> Enum.filter(&(&1.kind == :slot))
        |> Enum.map(& &1.slot_name)

      assert "evening_tasks" in slot_names
    end
  end
end
