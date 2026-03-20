defmodule Sheetwork.TemplateRoutines.SnapshotsTest do
  use Sheetwork.DataCase, async: false

  alias Sheetwork.Repo
  alias Sheetwork.Importer
  alias Sheetwork.Schema.{Container, Task, RoutineTemplate, RoutineTemplateSnapshot}
  alias Sheetwork.TemplateRoutines.Snapshots

  # ── Helpers ──────────────────────────────────────────────────────────────────

  defp seed_template_with(routines_fn \\ nil) do
    {:ok, container} = Repo.insert(%Container{kind: "routine_template", name: "routine_template"})
    Repo.delete_all(RoutineTemplate)
    {:ok, _} = Repo.insert(%RoutineTemplate{container_id: container.id})

    if routines_fn, do: routines_fn.(container)

    container
  end

  defp insert_routine(container, name, position, opts \\ []) do
    Repo.insert!(%Task{
      kind: :routine,
      text: name,
      container_id: container.id,
      order_key: Importer.order_key(position),
      only_tags: Keyword.get(opts, :only_tags, []),
      except_tags: Keyword.get(opts, :except_tags, []),
      only_insert: []
    })
  end

  # ── upsert_today_snapshot/0 ───────────────────────────────────────────────────

  describe "upsert_today_snapshot/0" do
    test "creates a snapshot row for tomorrow" do
      seed_template_with(fn container ->
        insert_routine(container, "Morning", 1)
        insert_routine(container, "Evening", 2)
      end)

      assert {:ok, snap} = Snapshots.upsert_today_snapshot()
      assert snap.valid_from == Date.utc_today() |> Date.add(1)
      assert is_list(snap.snapshot)
      assert length(snap.snapshot) == 2
      names = Enum.map(snap.snapshot, & &1["name"])
      assert "Morning" in names
      assert "Evening" in names
    end

    test "second upsert for same day overwrites tomorrow's snapshot" do
      seed_template_with(fn container ->
        insert_routine(container, "Morning", 1)
      end)

      {:ok, _} = Snapshots.upsert_today_snapshot()

      # Now add another routine and upsert again
      template = Repo.one!(RoutineTemplate)
      Repo.insert!(%Task{
        kind: :routine,
        text: "Afternoon",
        container_id: template.container_id,
        order_key: Importer.order_key(2),
        only_tags: [],
        except_tags: [],
        only_insert: []
      })

      {:ok, snap2} = Snapshots.upsert_today_snapshot()

      # Should still be only 1 row for today
      count = Repo.aggregate(RoutineTemplateSnapshot, :count)
      assert count == 1
      assert snap2.valid_from == Date.utc_today() |> Date.add(1)
      names = Enum.map(snap2.snapshot, & &1["name"])
      assert "Morning" in names
      assert "Afternoon" in names
    end

    test "snapshot preserves kind and tags" do
      seed_template_with(fn container ->
        Repo.insert!(%Task{
          kind: :routine,
          text: "Weekday Routine",
          container_id: container.id,
          order_key: Importer.order_key(1),
          only_tags: ["weekday"],
          except_tags: ["holiday"],
          only_insert: []
        })
      end)

      {:ok, snap} = Snapshots.upsert_today_snapshot()
      [r] = snap.snapshot
      assert r["name"] == "Weekday Routine"
      assert r["kind"] == "routine"
      assert r["only_tags"] == ["weekday"]
      assert r["except_tags"] == ["holiday"]
    end
  end

  # ── load_for_date/1 ────────────────────────────────────────────────────────────

  describe "load_for_date/1" do
    test "returns nil when no snapshots exist" do
      past = Date.add(Date.utc_today(), -5)
      assert Snapshots.load_for_date(past) == nil
    end

    test "returns nil when no snapshot is on or before the date" do
      # Insert a snapshot for tomorrow (unlikely, but testing boundary)
      future = Date.add(Date.utc_today(), 1)
      Repo.insert!(%RoutineTemplateSnapshot{
        valid_from: future,
        snapshot: [%{"id" => 1, "name" => "Future", "kind" => "routine", "position" => 0, "only_tags" => [], "except_tags" => [], "separator" => nil, "tasks" => []}]
      })

      past = Date.add(Date.utc_today(), -1)
      assert Snapshots.load_for_date(past) == nil
    end

    test "returns the most recent snapshot on or before the date" do
      # Two snapshots: one 10 days ago, one 3 days ago
      date_old = Date.add(Date.utc_today(), -10)
      date_recent = Date.add(Date.utc_today(), -3)

      Repo.insert!(%RoutineTemplateSnapshot{
        valid_from: date_old,
        snapshot: [%{"id" => 1, "name" => "Old Morning", "kind" => "routine", "position" => 0, "only_tags" => [], "except_tags" => [], "separator" => nil, "tasks" => []}]
      })

      Repo.insert!(%RoutineTemplateSnapshot{
        valid_from: date_recent,
        snapshot: [%{"id" => 2, "name" => "Recent Morning", "kind" => "routine", "position" => 0, "only_tags" => [], "except_tags" => [], "separator" => nil, "tasks" => []}]
      })

      # Looking up yesterday: should get the "recent" snapshot (3 days ago is before yesterday)
      yesterday = Date.add(Date.utc_today(), -1)
      routines = Snapshots.load_for_date(yesterday)
      assert is_list(routines)
      assert length(routines) == 1
      assert hd(routines).name == "Recent Morning"
    end

    test "returns the snapshot matching exactly the query date" do
      exact_date = Date.add(Date.utc_today(), -5)

      Repo.insert!(%RoutineTemplateSnapshot{
        valid_from: exact_date,
        snapshot: [%{"id" => 3, "name" => "Exact Match", "kind" => "routine", "position" => 0, "only_tags" => [], "except_tags" => [], "separator" => nil, "tasks" => []}]
      })

      routines = Snapshots.load_for_date(exact_date)
      assert is_list(routines)
      assert hd(routines).name == "Exact Match"
    end

    test "deserializes snapshot into %Routine{} structs with %Task{} children" do
      past = Date.add(Date.utc_today(), -2)

      Repo.insert!(%RoutineTemplateSnapshot{
        valid_from: past,
        snapshot: [
          %{
            "id" => 10,
            "name" => "Morning",
            "kind" => "routine",
            "position" => 0,
            "only_tags" => ["weekday"],
            "except_tags" => [],
            "separator" => nil,
            "tasks" => [
              %{
                "id" => 20,
                "kind" => "item",
                "text" => "Wake up",
                "order_key" => "000001",
                "important" => false,
                "appointment" => false,
                "core_task" => false,
                "highlight" => false,
                "only_tags" => [],
                "except_tags" => [],
                "only_insert" => [],
                "satisfies" => [],
                "applies" => [],
                "requires" => nil,
                "prefers" => [],
                "short_name" => nil,
                "slot_name" => nil,
                "separator" => nil
              }
            ]
          }
        ]
      })

      routines = Snapshots.load_for_date(past)
      assert is_list(routines)
      [routine] = routines
      assert routine.name == "Morning"
      assert routine.kind == :routine
      assert routine.only_tags == ["weekday"]
      assert length(routine.tasks) == 1
      [task] = routine.tasks
      assert task.text == "Wake up"
      assert task.kind == :item
    end
  end
end
