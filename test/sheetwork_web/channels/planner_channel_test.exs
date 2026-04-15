defmodule SheetworkWeb.PlannerChannelTest do
  use SheetworkWeb.ChannelCase, async: false

  import Ecto.Query

  alias Sheetwork.{WeekFactory, Repo}
  alias Sheetwork.Schema.{AppSetting, Container, Task, RoutineTemplate, SlotTrack, Day, ContextTag}
  alias Sheetwork.AccountsFixtures

  setup do
    user = AccountsFixtures.user_fixture()
    %{user: user}
  end

  defp seed_errands_template(user_id) do
    {:ok, container} = Repo.insert(%Container{kind: "routine_template"})
    Repo.delete_all(RoutineTemplate)
    {:ok, _} = Repo.insert(%RoutineTemplate{container_id: container.id, user_id: user_id})
    {:ok, rt} = Repo.insert(%Task{kind: :routine, text: "Morning", container_id: container.id, order_key: "0000", only_tags: [], except_tags: []})
    {:ok, errands_track} = Repo.insert(%SlotTrack{name: "errands", scope: "day", user_id: user_id})
    Repo.insert!(%Task{kind: :slot, slot_track_id: errands_track.id, container_id: container.id, parent_id: rt.id, order_key: "0000", only_tags: [], except_tags: []})
  end

  defp setup_week(%{user: user}) do
    seed_errands_template(user.id)
    {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])

    # Create a plain container for inbox tasks (slot_targets no longer auto-creates these)
    {:ok, inbox_container} = Repo.insert(%Container{kind: "week_slot"})
    {:ok, task} = Repo.insert(%Task{
      kind: :item, text: "Buy groceries",
      container_id: inbox_container.id,
      order_key: Task.order_key(1),
      satisfies: [], applies: [], requires: nil, only_tags: [], except_tags: [], only_insert: []
    })

    # Seed an errands task
    day = Repo.preload(saved, days: [insertion_containers: :slot_track]).days
          |> Enum.find(&(&1.day_of_week == 1))
    errands = Enum.find(day.insertion_containers, &(&1.slot_track.name == "errands"))
    {:ok, errands_task} = Repo.insert(%Task{
      kind: :item, text: "Post office",
      container_id: errands.id,
      order_key: Task.order_key(1),
      satisfies: [], applies: [], requires: nil, only_tags: [], except_tags: [], only_insert: []
    })

    %{saved: saved, inbox_task: task, errands_task: errands_task,
      inbox_container_id: inbox_container.id,
      errands_container_id: errands.id}
  end

  defp join_channel(user_id, start_date) do
    {:ok, _, socket} =
      SheetworkWeb.UserSocket
      |> socket("user_socket:#{user_id}", %{current_user_id: user_id})
      |> subscribe_and_join(SheetworkWeb.PlannerChannel, "planner:#{start_date}")

    socket
  end

  describe "join" do
    test "joins successfully", %{user: user} do
      {:ok, _saved} = WeekFactory.create(user.id, ~D[2026-01-05])
      assert {:ok, _, _socket} =
        SheetworkWeb.UserSocket
        |> socket("user_socket:#{user.id}", %{current_user_id: user.id})
        |> subscribe_and_join(SheetworkWeb.PlannerChannel, "planner:2026-01-05")
    end

    test "returns debug_level: off when no app setting", %{user: user} do
      {:ok, _} = WeekFactory.create(user.id, ~D[2026-01-05])
      assert {:ok, %{debug_level: "off"}, _socket} =
        SheetworkWeb.UserSocket
        |> socket("user_socket:#{user.id}", %{current_user_id: user.id})
        |> subscribe_and_join(SheetworkWeb.PlannerChannel, "planner:2026-01-05")
    end

    test "returns debug_level: normal when app setting is normal", %{user: user} do
      {:ok, _} = WeekFactory.create(user.id, ~D[2026-01-05])
      Repo.insert!(%AppSetting{key: "fe_debug_level", value: "normal", user_id: user.id})
      assert {:ok, %{debug_level: "normal"}, _socket} =
        SheetworkWeb.UserSocket
        |> socket("user_socket:#{user.id}", %{current_user_id: user.id})
        |> subscribe_and_join(SheetworkWeb.PlannerChannel, "planner:2026-01-05")
    end

    test "returns debug_level: verbose when app setting is verbose", %{user: user} do
      {:ok, _} = WeekFactory.create(user.id, ~D[2026-01-05])
      Repo.insert!(%AppSetting{key: "fe_debug_level", value: "verbose", user_id: user.id})
      assert {:ok, %{debug_level: "verbose"}, _socket} =
        SheetworkWeb.UserSocket
        |> socket("user_socket:#{user.id}", %{current_user_id: user.id})
        |> subscribe_and_join(SheetworkWeb.PlannerChannel, "planner:2026-01-05")
    end

    test "rejects join when socket has no current_user_id" do
      assert {:error, %{reason: "unauthorized"}} =
        SheetworkWeb.UserSocket
        |> socket("anon", %{})
        |> subscribe_and_join(SheetworkWeb.PlannerChannel, "planner:2026-01-05")
    end
  end

  describe "log handler" do
    test "ignores log messages when debug_level is off (no crash)", %{user: user} do
      {:ok, _} = WeekFactory.create(user.id, ~D[2026-01-05])
      socket = join_channel(user.id, "2026-01-05")
      push(socket, "log", %{"msg" => "hello"})
      assert Process.alive?(socket.channel_pid)
    end

    test "accepts log messages when debug_level is normal (no crash)", %{user: user} do
      {:ok, _} = WeekFactory.create(user.id, ~D[2026-01-05])
      Repo.insert!(%AppSetting{key: "fe_debug_level", value: "normal", user_id: user.id})
      File.mkdir_p!("tmp")
      {:ok, _, socket} =
        SheetworkWeb.UserSocket
        |> socket("user_socket:#{user.id}", %{current_user_id: user.id})
        |> subscribe_and_join(SheetworkWeb.PlannerChannel, "planner:2026-01-05")
      push(socket, "log", %{"msg" => "test log"})
      assert Process.alive?(socket.channel_pid)
    end
  end

  describe "add_task" do
    setup :setup_week

    test "creates a new task in the container", %{inbox_container_id: cid, user: user} do
      socket = join_channel(user.id, "2026-01-05")
      ref = push(socket, "add_task", %{"container_id" => cid, "text" => "New task"})
      assert_reply ref, :ok, %{week: _}
      assert Repo.one(from t in Task, where: t.container_id == ^cid and t.text == "New task")
    end

    test "broadcasts week_updated to all subscribers", %{inbox_container_id: cid, user: user} do
      socket = join_channel(user.id, "2026-01-05")
      push(socket, "add_task", %{"container_id" => cid, "text" => "Broadcast test"})
      assert_receive %Phoenix.Socket.Message{event: "week_updated", payload: %{week: _}}, 500
    end
  end

  describe "delete_task" do
    setup :setup_week

    test "removes the task from DB", %{inbox_task: task, user: user} do
      socket = join_channel(user.id, "2026-01-05")
      ref = push(socket, "delete_task", %{"task_id" => task.id})
      assert_reply ref, :ok, %{week: _}
      refute Repo.get(Task, task.id)
    end
  end

  describe "update_task" do
    setup :setup_week

    test "updates text and satisfies", %{inbox_task: task, user: user} do
      socket = join_channel(user.id, "2026-01-05")
      ref = push(socket, "update_task", %{"task_id" => task.id, "text" => "Updated", "satisfies" => ["movie"], "requires" => nil})
      assert_reply ref, :ok, %{week: _}
      updated = Repo.get!(Task, task.id)
      assert updated.text == "Updated"
      assert updated.satisfies == ["movie"]
    end

    test "sets important flag to true", %{inbox_task: task, user: user} do
      socket = join_channel(user.id, "2026-01-05")
      ref = push(socket, "update_task", %{"task_id" => task.id, "important" => true})
      assert_reply ref, :ok, %{week: _}
      assert Repo.get!(Task, task.id).important == true
    end

    test "clears important flag", %{inbox_task: task, user: user} do
      Repo.update_all(from(t in Task, where: t.id == ^task.id), set: [important: true])
      socket = join_channel(user.id, "2026-01-05")
      ref = push(socket, "update_task", %{"task_id" => task.id, "important" => false})
      assert_reply ref, :ok, %{week: _}
      assert Repo.get!(Task, task.id).important == false
    end

    test "sets appointment flag to true", %{inbox_task: task, user: user} do
      socket = join_channel(user.id, "2026-01-05")
      ref = push(socket, "update_task", %{"task_id" => task.id, "appointment" => true})
      assert_reply ref, :ok, %{week: _}
      assert Repo.get!(Task, task.id).appointment == true
    end
  end

  describe "update_day_tags" do
    setup :setup_week

    test "updates context tags on the day", %{saved: week, user: user} do
      day = Enum.find(week.days, &(&1.day_of_week == 1))
      socket = join_channel(user.id, "2026-01-05")
      ref = push(socket, "update_day_tags", %{"day_id" => day.id, "tags" => ["gym", "commute"]})
      assert_reply ref, :ok, %{week: _}
      reloaded = Repo.preload(Repo.get!(Day, day.id), :context_tags)
      tag_names = Enum.map(reloaded.context_tags, & &1.name) |> Enum.sort()
      assert tag_names == ["commute", "gym"]
    end

    test "sets layout when provided", %{saved: week, user: user} do
      day = Enum.find(week.days, &(&1.day_of_week == 1))
      socket = join_channel(user.id, "2026-01-05")
      ref = push(socket, "update_day_tags", %{"day_id" => day.id, "tags" => [], "layout" => "pinned"})
      assert_reply ref, :ok, %{week: _}
      assert Repo.get!(Day, day.id).layout == "pinned"
    end

    test "clears layout when null provided", %{saved: week, user: user} do
      day = Enum.find(week.days, &(&1.day_of_week == 1))
      Repo.update_all(from(d in Day, where: d.id == ^day.id), set: [layout: "pinned"])
      socket = join_channel(user.id, "2026-01-05")
      ref = push(socket, "update_day_tags", %{"day_id" => day.id, "tags" => [], "layout" => nil})
      assert_reply ref, :ok, %{week: _}
      assert Repo.get!(Day, day.id).layout == nil
    end

    test "does not touch layout when key absent", %{saved: week, user: user} do
      day = Enum.find(week.days, &(&1.day_of_week == 1))
      Repo.update_all(from(d in Day, where: d.id == ^day.id), set: [layout: "crammed"])
      socket = join_channel(user.id, "2026-01-05")
      ref = push(socket, "update_day_tags", %{"day_id" => day.id, "tags" => []})
      assert_reply ref, :ok, %{week: _}
      assert Repo.get!(Day, day.id).layout == "crammed"
    end

    test "sets tags_customized: true on the day", %{saved: week, user: user} do
      day = Enum.find(week.days, &(&1.day_of_week == 1))
      assert Repo.get!(Day, day.id).tags_customized == false
      socket = join_channel(user.id, "2026-01-05")
      ref = push(socket, "update_day_tags", %{"day_id" => day.id, "tags" => ["gym"]})
      assert_reply ref, :ok, %{week: _}
      assert Repo.get!(Day, day.id).tags_customized == true
    end
  end

  describe "reset_day_tags" do
    setup :setup_week

    test "resets tags to defaults and clears tags_customized", %{saved: week, user: user} do
      alias Sheetwork.Schema.DefaultDayTag
      day = Enum.find(week.days, &(&1.day_of_week == 1))

      Repo.update_all(from(d in Day, where: d.id == ^day.id), set: [tags_customized: true])
      Repo.insert!(%DefaultDayTag{day_of_week: 1, tag_name: "default-test-tag"})
      Repo.insert!(%ContextTag{name: "default-test-tag"})

      socket = join_channel(user.id, "2026-01-05")
      ref = push(socket, "reset_day_tags", %{"day_id" => day.id})
      assert_reply ref, :ok, %{week: _}

      reloaded = Repo.preload(Repo.get!(Day, day.id), :context_tags)
      assert reloaded.tags_customized == false
      assert Enum.any?(reloaded.context_tags, &(&1.name == "default-test-tag"))
    end

    test "broadcasts week_updated after reset", %{saved: week, user: user} do
      day = Enum.find(week.days, &(&1.day_of_week == 1))
      socket = join_channel(user.id, "2026-01-05")
      push(socket, "reset_day_tags", %{"day_id" => day.id})
      assert_receive %Phoenix.Socket.Message{event: "week_updated", payload: %{week: _}}, 500
    end
  end

  describe "move_task" do
    setup :setup_week

    test "moves task to a different container", %{inbox_task: task, errands_container_id: dst_cid, user: user} do
      socket = join_channel(user.id, "2026-01-05")
      ref = push(socket, "move_task", %{"task_id" => task.id, "dst_container_id" => dst_cid, "position" => 1})
      assert_reply ref, :ok, %{week: _}
      moved = Repo.get!(Task, task.id)
      assert moved.container_id == dst_cid
    end
  end

  describe "move_task_to_date (virtual day materialization)" do
    setup do
      user = AccountsFixtures.user_fixture()
      seed_errands_template(user.id)

      now = DateTime.utc_now() |> DateTime.truncate(:second)
      Repo.insert_all(ContextTag, [%{name: "open-day", inserted_at: now, updated_at: now}], on_conflict: :nothing)
      Repo.insert_all("default_day_tags", [%{day_of_week: 1, tag_name: "open-day"}], on_conflict: :nothing)

      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])
      monday = Repo.preload(saved, :days).days |> Enum.find(&(&1.day_of_week == 1))
      Repo.delete_all(from d in Day, where: d.id == ^monday.id)

      {:ok, inbox_container} = Repo.insert(%Container{kind: "week_slot"})
      {:ok, task} = Repo.insert(%Task{
        kind: :item, text: "Virtual drop test",
        container_id: inbox_container.id,
        order_key: Task.order_key(1),
        satisfies: [], applies: [], requires: nil, only_tags: [], except_tags: [], only_insert: []
      })

      %{saved: saved, task: task, user: user}
    end

    test "materializes the day and moves the task into the errands slot", %{task: task, user: user} do
      socket = join_channel(user.id, "2026-01-05")
      ref = push(socket, "move_task_to_date", %{
        "task_id" => task.id,
        "date" => "2026-01-05",
        "slot_name" => "errands",
        "position" => 1
      })
      assert_reply ref, :ok, %{week: _}

      assert %Day{} = day = Repo.get_by(Day, date: ~D[2026-01-05])
      moved = Repo.get!(Task, task.id)
      errands_container = Repo.one!(from c in Container,
        join: st in SlotTrack, on: c.slot_track_id == st.id,
        where: c.day_id == ^day.id and st.name == "errands")
      assert moved.container_id == errands_container.id
    end

    test "materializes the day and moves the task into day_inbox slot", %{task: task, user: user} do
      socket = join_channel(user.id, "2026-01-05")
      ref = push(socket, "move_task_to_date", %{
        "task_id" => task.id,
        "date" => "2026-01-05",
        "slot_name" => "day_inbox",
        "position" => 1
      })
      assert_reply ref, :ok, %{week: _}

      day = Repo.get_by!(Day, date: ~D[2026-01-05])
      moved = Repo.get!(Task, task.id)
      assert moved.container_id == day.day_inbox_container_id
    end

    test "applies default context tags when materializing", %{task: task, user: user} do
      socket = join_channel(user.id, "2026-01-05")
      ref = push(socket, "move_task_to_date", %{
        "task_id" => task.id,
        "date" => "2026-01-05",
        "slot_name" => "day_inbox",
        "position" => 1
      })
      assert_reply ref, :ok, %{week: _}

      day = Repo.get_by!(Day, date: ~D[2026-01-05])
      tag_names = Repo.all(from ct in ContextTag,
        join: dct in "day_context_tags", on: dct.context_tag_id == ct.id,
        where: dct.day_id == ^day.id,
        select: ct.name)
      assert "open-day" in tag_names
    end

    test "is idempotent — second drop does not duplicate day or tags", %{task: task, user: user} do
      socket = join_channel(user.id, "2026-01-05")
      ref1 = push(socket, "move_task_to_date", %{
        "task_id" => task.id,
        "date" => "2026-01-05",
        "slot_name" => "day_inbox",
        "position" => 1
      })
      assert_reply ref1, :ok, %{week: _}
      ref2 = push(socket, "move_task_to_date", %{
        "task_id" => task.id,
        "date" => "2026-01-05",
        "slot_name" => "day_inbox",
        "position" => 1
      })
      assert_reply ref2, :ok, %{week: _}

      assert Repo.aggregate(from(d in Day, where: d.date == ^~D[2026-01-05]), :count) == 1
    end
  end
end
