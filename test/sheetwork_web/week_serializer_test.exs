defmodule SheetworkWeb.WeekSerializerTest do
  @moduledoc """
  Tests for WeekSerializer.week_json/1 — specifically slot_registry shape and
  compute_scheduled_data (task matching via slot_track.tags).
  """
  use Sheetwork.DataCase, async: false

  import Ecto.Query

  alias Sheetwork.{Repo, Importer}
  alias Sheetwork.Schema.{SlotTrack, SchedulingTarget, Container, Task}
  alias SheetworkWeb.WeekSerializer

  @base_data %{
    "template" => "weekly",
    "paper" => "a5",
    "blanklist_width" => "85%",
    "reflection_item_height" => "8em",
    "week_date_range" => %{"start" => "2026-01-05", "end" => "2026-01-11"},
    "core_habits" => [],
    "daily_checklist_section" => %{"layout" => "flow", "num_cols" => 3, "routines" => []},
    "days" => %{},
    "reflection_items" => []
  }

  defp insert_track!(attrs) do
    Repo.insert!(struct(SlotTrack, Map.merge(%{scope: "day", offers: []}, attrs)))
  end

  defp load_week(saved) do
    WeekSerializer.load_week_by_id(saved.id)
  end

  # ── slot_registry in week_json ─────────────────────────────────────────────

  describe "week_json/1 slot_registry" do
    test "includes label, scope, and offers for each slot_track" do
      Repo.delete_all(SlotTrack)
      insert_track!(%{name: "shibuya_am", display_name: "Shibuya AM", scope: "day", offers: ["in-shibuya", "morning"]})
      insert_track!(%{name: "errands", display_name: "Errands", scope: "week", offers: []})

      {:ok, saved} = Importer.import_weekly_map(@base_data)
      week_data = load_week(saved) |> WeekSerializer.week_json()

      reg = week_data.slot_registry
      assert reg["shibuya_am"][:label] == "Shibuya AM"
      assert reg["shibuya_am"][:scope] == "day"
      assert reg["shibuya_am"][:offers] == ["in-shibuya", "morning"]

      assert reg["errands"][:label] == "Errands"
      assert reg["errands"][:offers] == []
    end

    test "falls back to slot name when display_name is nil" do
      Repo.delete_all(SlotTrack)
      insert_track!(%{name: "lunch", scope: "day"})

      {:ok, saved} = Importer.import_weekly_map(@base_data)
      week_data = load_week(saved) |> WeekSerializer.week_json()

      assert week_data.slot_registry["lunch"][:label] == "lunch"
    end
  end

  # ── compute_scheduled_data via scheduling_target name ────────────────────────

  describe "week_json/1 scheduled_counts" do
    setup do
      Repo.delete_all(SchedulingTarget)
      Repo.insert!(%SchedulingTarget{name: "errands"})

      # Create the slot_track before importing so the importer creates its insertion containers
      {:ok, test_track} = Repo.insert(%SlotTrack{name: "test_slot", display_name: "Test Slot", scope: "day", offers: []})
      {:ok, saved} = Importer.import_weekly_map(@base_data)

      # Find the insertion container the importer created for test_slot on Monday
      week = Repo.preload(saved, days: [])
      monday = Enum.find(week.days, &(&1.day_of_week == 1))
      ins = Repo.get_by!(Container, kind: "insertion", slot_track_id: test_track.id, day_id: monday.id)

      {:ok, saved: saved, ins: ins}
    end

    test "counts insertion tasks whose satisfies matches scheduling_target name", %{saved: saved, ins: ins} do

      # Insert a task that satisfies "errands"
      Repo.insert!(%Task{
        text: "Post office", kind: :item, order_key: "000001",
        container_id: ins.id, only_tags: [], except_tags: [],
        satisfies: ["errands"]
      })

      week_data = load_week(saved) |> WeekSerializer.week_json()

      assert week_data.scheduled_counts["errands"] == 1
    end

    test "does not count tasks with non-matching satisfies", %{saved: saved, ins: ins} do
      Repo.insert!(%Task{
        text: "Grocery run", kind: :item, order_key: "000001",
        container_id: ins.id, only_tags: [], except_tags: [],
        satisfies: ["chores"]  # wrong tag
      })

      week_data = load_week(saved) |> WeekSerializer.week_json()

      assert week_data.scheduled_counts["errands"] == 0
    end

    test "tasks with no satisfies appear in untagged_items", %{saved: saved, ins: ins} do
      Repo.insert!(%Task{
        text: "Random thing", kind: :item, order_key: "000001",
        container_id: ins.id, only_tags: [], except_tags: [],
        satisfies: []
      })

      week_data = load_week(saved) |> WeekSerializer.week_json()

      assert Enum.any?(week_data.untagged_items, &(&1.text == "Random thing"))
    end

    test "appointment tasks do not appear in untagged_items", %{saved: saved, ins: ins} do
      Repo.insert!(%Task{
        text: "Dentist", kind: :item, order_key: "000001",
        container_id: ins.id, only_tags: [], except_tags: [],
        satisfies: [], appointment: true
      })

      week_data = load_week(saved) |> WeekSerializer.week_json()

      refute Enum.any?(week_data.untagged_items, &(&1.text == "Dentist"))
    end
  end

  # ── slot_targets in week_json ──────────────────────────────────────────────

  describe "week_json/1 slot_targets" do
    test "builds slot_targets from scheduling_targets with target value" do
      Repo.delete_all(SchedulingTarget)
      Repo.insert!(%SchedulingTarget{name: "chores", display_name: "Chores", target: "2-8"})

      {:ok, saved} = Importer.import_weekly_map(@base_data)
      week_data = load_week(saved) |> WeekSerializer.week_json()

      assert week_data.slot_targets["chores"]["target"] == "2-8"
    end
  end
end
