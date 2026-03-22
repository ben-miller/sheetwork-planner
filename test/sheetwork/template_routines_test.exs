defmodule Sheetwork.TemplateRoutinesTest do
  use Sheetwork.DataCase, async: false

  alias Sheetwork.Repo
  alias Sheetwork.Importer
  alias Sheetwork.Schema.{Container, Task, RoutineTemplate, RoutineTemplateSnapshot}
  alias Sheetwork.TemplateRoutines


  defp seed_template_with_routine(name) do
    {:ok, container} = Repo.insert(%Container{kind: "routine_template"})
    Repo.delete_all(RoutineTemplate)
    {:ok, _} = Repo.insert(%RoutineTemplate{container_id: container.id})
    Repo.insert!(%Task{
      kind: :routine, text: name, container_id: container.id,
      order_key: Importer.order_key(1), only_tags: [], except_tags: [], only_insert: []
    })
    container
  end

  defp insert_snapshot(valid_from, routines_json) do
    Repo.insert!(%RoutineTemplateSnapshot{
      valid_from: valid_from,
      snapshot: routines_json,
    })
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
end
