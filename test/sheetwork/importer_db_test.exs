defmodule Sheetwork.ImporterDbTest do
  # Tests the DB-persist path: container creation and task movement.
  use Sheetwork.DataCase, async: false

  import Ecto.Query

  alias Sheetwork.{Importer, Repo, TemplateRoutines}
  alias Sheetwork.Schema.{Container, Task, RoutineTemplate, SlotTrack}

  @base_data %{
    "template" => "weekly",
    "paper" => "a5",
    "blanklist_width" => "85%",
    "reflection_item_height" => "8em",
    "week_date_range" => %{"start" => "2026-01-05", "end" => "2026-01-11"},
    "core_habits" => [],
    "daily_checklist_section" => %{
      "layout" => "flow",
      "num_cols" => 3,
      "routines" => []
    },
    "days" => %{},
    "reflection_items" => []
  }

  # Seed a minimal routine template with an errands slot so insertion containers
  # get pre-created on import.
  defp seed_template_with_errands do
    {:ok, container} = Repo.insert(%Container{kind: "routine_template"})
    Repo.delete_all(RoutineTemplate)
    {:ok, template} = Repo.insert(%RoutineTemplate{container_id: container.id})

    # Routine task
    {:ok, routine_task} = Repo.insert(%Task{
      kind: :routine, text: "Morning", container_id: container.id,
      order_key: "0000", only_tags: [], except_tags: []
    })

    # Slot task child → creates slot_track + triggers errands insertion pre-creation
    {:ok, errands_track} = Repo.insert(%SlotTrack{name: "errands", scope: "day"})
    Repo.insert!(%Task{
      kind: :slot, slot_track_id: errands_track.id, container_id: container.id,
      parent_id: routine_task.id, order_key: "0000", only_tags: [], except_tags: []
    })

    template
  end

  defp monday_errands_container(saved) do
    week = Repo.preload(saved, days: [insertion_containers: :slot_track])
    monday = Enum.find(week.days, &(&1.day_of_week == 1))
    Enum.find(monday.insertion_containers, &(&1.slot_track.name == "errands"))
  end

  describe "import_weekly_map/1 — container creation" do
    test "creates a container row for each insertion referenced by the template" do
      seed_template_with_errands()
      {:ok, saved} = Importer.import_weekly_map(@base_data)

      container = monday_errands_container(saved)
      assert container.kind == "insertion"
      assert container.slot_track.name == "errands"
    end

    test "insertion container is created but starts empty (tasks are DB-owned)" do
      seed_template_with_errands()
      {:ok, saved} = Importer.import_weekly_map(@base_data)

      container = monday_errands_container(saved)
      tasks = Repo.all(from t in Task, where: t.container_id == ^container.id)

      assert tasks == []
    end

    test "slot_names/0 returns slot names from the template" do
      seed_template_with_errands()
      assert "errands" in TemplateRoutines.slot_names()
    end
  end

  describe "task move operation" do
    test "a task can be moved between insertion containers" do
      seed_template_with_errands()
      {:ok, saved} = Importer.import_weekly_map(@base_data)

      week = Repo.preload(saved, days: [insertion_containers: :slot_track])
      monday = Enum.find(week.days, &(&1.day_of_week == 1))
      errands = Enum.find(monday.insertion_containers, &(&1.slot_track.name == "errands"))

      # Seed a second insertion container on monday
      {:ok, other_container} = Repo.insert(%Container{kind: "insertion"})

      {:ok, task} = Repo.insert(%Task{
        text: "Mail slip",
        kind: :item,
        order_key: "000001",
        container_id: errands.id,
        only_tags: [], except_tags: []
      })

      {:ok, moved} =
        task
        |> Ecto.Changeset.change(container_id: other_container.id)
        |> Repo.update()

      assert moved.container_id == other_container.id
      assert Repo.all(from t in Task, where: t.container_id == ^errands.id) == []
    end
  end
end
