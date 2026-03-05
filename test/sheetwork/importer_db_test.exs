defmodule Sheetwork.ImporterDbTest do
  # Tests the DB-persist path: container creation and task movement.
  use Sheetwork.DataCase, async: false

  import Ecto.Query

  alias Sheetwork.{Importer, Repo}
  alias Sheetwork.Schema.Task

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
      "routines" => [
        %{"name" => "Morning", "items" => ["Wake up", "Brush teeth"]}
      ]
    },
    "days" => %{
      "mon" => %{
        "insertions" => [
          %{"insertion" => "errands", "items" => ["Post office", "Return books"]}
        ]
      }
    },
    "reflection_items" => []
  }

  # Navigate to Monday's Morning routine container via the saved week.
  defp monday_morning_container(saved) do
    week = Repo.preload(saved, days: [schedule: [routines: :container]])
    monday = Enum.find(week.days, &(&1.day_of_week == 1))
    morning = Enum.find(monday.schedule.routines, &(&1.name == "Morning"))
    morning.container
  end

  defp monday_errands_container(saved) do
    week = Repo.preload(saved, days: [insertions: :container])
    monday = Enum.find(week.days, &(&1.day_of_week == 1))
    errands = Enum.find(monday.insertions, &(&1.name == "errands"))
    errands.container
  end

  describe "import_weekly_map/1 — container creation" do
    test "creates a container row for each routine" do
      {:ok, saved} = Importer.import_weekly_map(@base_data)
      container = monday_morning_container(saved)
      assert container.kind == "routine"
      assert container.name == "Morning"
    end

    test "creates a container row for each insertion" do
      {:ok, saved} = Importer.import_weekly_map(@base_data)
      container = monday_errands_container(saved)
      assert container.kind == "insertion"
      assert container.name == "errands"
    end

    test "routine container owns the routine's tasks" do
      {:ok, saved} = Importer.import_weekly_map(@base_data)
      container = monday_morning_container(saved)
      tasks = Repo.all(from t in Task, where: t.container_id == ^container.id, order_by: t.order_key)

      assert length(tasks) == 2
      assert Enum.map(tasks, & &1.text) == ["Wake up", "Brush teeth"]
    end

    test "insertion container owns the insertion's tasks" do
      {:ok, saved} = Importer.import_weekly_map(@base_data)
      container = monday_errands_container(saved)
      tasks = Repo.all(from t in Task, where: t.container_id == ^container.id, order_by: t.order_key)

      assert length(tasks) == 2
      assert Enum.map(tasks, & &1.text) == ["Post office", "Return books"]
    end
  end

  describe "task move operation" do
    test "a task can be moved from a routine container to an insertion container" do
      {:ok, saved} = Importer.import_weekly_map(@base_data)

      routine_container = monday_morning_container(saved)
      insertion_container = monday_errands_container(saved)

      task = Repo.one!(from t in Task, where: t.container_id == ^routine_container.id and t.text == "Wake up")

      # move it
      {:ok, moved} =
        task
        |> Ecto.Changeset.change(container_id: insertion_container.id)
        |> Repo.update()

      assert moved.container_id == insertion_container.id

      # now in insertion container
      insertion_task_ids =
        Repo.all(from t in Task, where: t.container_id == ^insertion_container.id)
        |> Enum.map(& &1.id)

      assert task.id in insertion_task_ids

      # no longer in routine container
      routine_task_ids =
        Repo.all(from t in Task, where: t.container_id == ^routine_container.id)
        |> Enum.map(& &1.id)

      refute task.id in routine_task_ids
    end
  end
end
