defmodule SheetworkWeb.PlannerChannelTest do
  use SheetworkWeb.ChannelCase, async: false

  import Ecto.Query

  alias Sheetwork.{Importer, Repo}
  alias Sheetwork.Schema.{Container, Task, RoutineTemplate}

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
      "routines" => [%{"name" => "Morning", "items" => ["Wake up", %{"insert" => "errands"}]}]
    },
    "days" => %{},
    "slot_targets" => %{
      "inbox" => %{"scope" => "week"}
    },
    "reflection_items" => []
  }

  defp seed_errands_template do
    {:ok, container} = Repo.insert(%Container{kind: "routine_template", name: "routine_template"})
    Repo.delete_all(RoutineTemplate)
    {:ok, _} = Repo.insert(%RoutineTemplate{container_id: container.id})
    {:ok, rt} = Repo.insert(%Task{kind: :routine, text: "Morning", container_id: container.id, order_key: "0000", only_tags: [], except_tags: []})
    Repo.insert!(%Task{kind: :slot, slot_name: "errands", container_id: container.id, parent_id: rt.id, order_key: "0000", only_tags: [], except_tags: []})
  end

  defp setup_week(_ctx) do
    seed_errands_template()
    {:ok, saved} = Importer.import_weekly_map(@base_data)

    # Seed an inbox task directly (simulating prior user action)
    week = Repo.preload(saved, week_slots: :container)
    inbox = Enum.find(week.week_slots, &(&1.slot_type == "inbox"))
    {:ok, task} = Repo.insert(%Task{
      kind: :item, text: "Buy groceries",
      container_id: inbox.container_id,
      order_key: Importer.order_key(1),
      satisfies: [], applies: [], requires: nil, prefers: [], only_tags: [], except_tags: [], only_insert: []
    })

    # Seed an errands task
    day = Repo.preload(saved, days: [insertions: :container]).days
          |> Enum.find(&(&1.day_of_week == 1))
    errands = Enum.find(day.insertions, &(&1.name == "errands"))
    {:ok, errands_task} = Repo.insert(%Task{
      kind: :item, text: "Post office",
      container_id: errands.container_id,
      order_key: Importer.order_key(1),
      satisfies: [], applies: [], requires: nil, prefers: [], only_tags: [], except_tags: [], only_insert: []
    })

    %{saved: saved, inbox_task: task, errands_task: errands_task,
      inbox_container_id: inbox.container_id,
      errands_container_id: errands.container_id}
  end

  defp join_channel(start_date) do
    {:ok, _, socket} =
      SheetworkWeb.UserSocket
      |> socket("user_id", %{})
      |> subscribe_and_join(SheetworkWeb.PlannerChannel, "planner:#{start_date}")

    socket
  end

  describe "join" do
    test "joins successfully" do
      {:ok, _saved} = Importer.import_weekly_map(@base_data)
      assert {:ok, _, _socket} =
        SheetworkWeb.UserSocket
        |> socket("user_id", %{})
        |> subscribe_and_join(SheetworkWeb.PlannerChannel, "planner:2026-01-05")
    end
  end

  describe "add_task" do
    setup :setup_week

    test "creates a new task in the container", %{inbox_container_id: cid} do
      socket = join_channel("2026-01-05")
      ref = push(socket, "add_task", %{"container_id" => cid, "text" => "New task"})
      assert_reply ref, :ok, %{week: _}
      assert Repo.one(from t in Task, where: t.container_id == ^cid and t.text == "New task")
    end

    test "broadcasts week_updated to all subscribers", %{inbox_container_id: cid} do
      socket = join_channel("2026-01-05")
      push(socket, "add_task", %{"container_id" => cid, "text" => "Broadcast test"})
      assert_broadcast "week_updated", %{week: _}
    end
  end

  describe "delete_task" do
    setup :setup_week

    test "removes the task from DB", %{inbox_task: task} do
      socket = join_channel("2026-01-05")
      ref = push(socket, "delete_task", %{"task_id" => task.id})
      assert_reply ref, :ok, %{week: _}
      refute Repo.get(Task, task.id)
    end
  end

  describe "update_task" do
    setup :setup_week

    test "updates text and satisfies", %{inbox_task: task} do
      socket = join_channel("2026-01-05")
      ref = push(socket, "update_task", %{"task_id" => task.id, "text" => "Updated", "satisfies" => ["movie"], "requires" => nil, "prefers" => []})
      assert_reply ref, :ok, %{week: _}
      updated = Repo.get!(Task, task.id)
      assert updated.text == "Updated"
      assert updated.satisfies == ["movie"]
    end
  end

  describe "move_task" do
    setup :setup_week

    test "moves task to a different container", %{inbox_task: task, errands_container_id: dst_cid} do
      socket = join_channel("2026-01-05")
      ref = push(socket, "move_task", %{"task_id" => task.id, "dst_container_id" => dst_cid, "position" => 1})
      assert_reply ref, :ok, %{week: _}
      moved = Repo.get!(Task, task.id)
      assert moved.container_id == dst_cid
    end
  end
end
