defmodule SheetworkWeb.Api.TemplateRoutineControllerTest do
  use SheetworkWeb.ConnCase, async: false

  import Ecto.Query

  alias Sheetwork.Repo
  alias Sheetwork.Schema.Task
  alias Sheetwork.Schema.{Container, Task, RoutineTemplate, RoutineTemplateSnapshot}

  setup :register_and_log_in_user

  # ── Helpers ──────────────────────────────────────────────────────────────────

  defp seed_template(user_id) do
    {:ok, container} = Repo.insert(%Container{kind: "routine_template"})
    Repo.delete_all(RoutineTemplate)
    {:ok, _} = Repo.insert(%RoutineTemplate{container_id: container.id, user_id: user_id})

    {:ok, morning} =
      Repo.insert(%Task{
        kind: :routine,
        text: "Morning",
        container_id: container.id,
        order_key: Task.order_key(1),
        only_tags: ["weekday"],
        except_tags: [],
        only_insert: []
      })

    Repo.insert!(%Task{
      kind: :item,
      text: "Wake up",
      container_id: container.id,
      parent_id: morning.id,
      order_key: Task.order_key(1),
      only_tags: [],
      except_tags: [],
      only_insert: []
    })

    {:ok, gym} =
      Repo.insert(%Task{
        kind: :routine,
        text: "Gym",
        container_id: container.id,
        order_key: Task.order_key(2),
        only_tags: [],
        except_tags: [],
        only_insert: []
      })

    {container, morning, gym}
  end

  # ── GET /api/template ─────────────────────────────────────────────────────────

  describe "index" do
    test "returns empty list when no template exists", %{conn: conn} do
      Repo.delete_all(RoutineTemplate)
      conn = get(conn, ~p"/api/template")
      assert %{"routines" => []} = json_response(conn, 200)
    end

    test "returns all root routines with yaml and items", %{conn: conn, user: user} do
      seed_template(user.id)
      conn = get(conn, ~p"/api/template")
      %{"routines" => routines} = json_response(conn, 200)
      assert length(routines) == 2

      morning = Enum.find(routines, &(&1["name"] == "Morning"))
      assert morning["kind"] == "routine"
      assert morning["only_tags"] == ["weekday"]
      assert morning["yaml"] =~ "routine: Morning"
      assert morning["yaml"] =~ "only: [weekday]"
      assert [%{"text" => "Wake up"}] = morning["items"]
    end

    test "yaml field contains items list", %{conn: conn, user: user} do
      seed_template(user.id)
      conn = get(conn, ~p"/api/template")
      %{"routines" => routines} = json_response(conn, 200)
      morning = Enum.find(routines, &(&1["name"] == "Morning"))
      assert morning["yaml"] =~ "Wake up"
    end
  end

  # ── PUT /api/template/routines/:id ───────────────────────────────────────────

  describe "update" do
    test "updates name and replaces children from valid YAML", %{conn: conn, user: user} do
      {_container, morning, _gym} = seed_template(user.id)

      new_yaml = """
      routine: Morning Revised
      only: [weekday]
      items:
        - Shower
        - Breakfast
      """

      conn = put(conn, ~p"/api/template/routines/#{morning.id}", %{yaml: new_yaml})
      result = json_response(conn, 200)

      assert result["name"] == "Morning Revised"
      assert result["only_tags"] == ["weekday"]
      assert result["yaml"] =~ "Morning Revised"

      old_children = Repo.all(from t in Task, where: t.parent_id == ^morning.id)
      texts = Enum.map(old_children, & &1.text)
      assert "Shower" in texts
      assert "Breakfast" in texts
      refute "Wake up" in texts
    end

    test "creates a snapshot after update", %{conn: conn, user: user} do
      {_container, morning, _gym} = seed_template(user.id)

      new_yaml = "routine: Morning Updated\nitems:\n  - Coffee\n"
      put(conn, ~p"/api/template/routines/#{morning.id}", %{yaml: new_yaml})

      count = Repo.aggregate(RoutineTemplateSnapshot, :count)
      assert count >= 1

      snap = Repo.one!(from s in RoutineTemplateSnapshot, order_by: [desc: s.inserted_at], limit: 1)
      assert snap.valid_from == Date.utc_today() |> Date.add(1)
      names = Enum.map(snap.snapshot, & &1["name"])
      assert "Morning Updated" in names
    end

    test "saving core_habits YAML preserves kind: :core_habits in the DB", %{conn: conn, user: user} do
      {container, _morning, _gym} = seed_template(user.id)

      core = Repo.insert!(%Task{
        kind: :core_habits, text: "Core Habits",
        container_id: container.id, order_key: Task.order_key(3),
        only_tags: [], except_tags: [], only_insert: []
      })

      yaml = "core_habits:\n  - Meditate\n  - Run\n"
      conn = put(conn, ~p"/api/template/routines/#{core.id}", %{yaml: yaml})
      assert json_response(conn, 200)

      updated = Repo.get!(Task, core.id)
      assert updated.kind == :core_habits
    end

    test "can change kind from routine to hint_block", %{conn: conn, user: user} do
      {_container, morning, _gym} = seed_template(user.id)

      new_yaml = """
      hint_block: Tips
      hints:
        - Study hard
      """

      conn = put(conn, ~p"/api/template/routines/#{morning.id}", %{yaml: new_yaml})
      result = json_response(conn, 200)
      assert result["kind"] == "hint_block"
      assert result["name"] == "Tips"
    end

    test "returns 422 for YAML missing routine key", %{conn: conn, user: user} do
      {_container, morning, _gym} = seed_template(user.id)

      conn = put(conn, ~p"/api/template/routines/#{morning.id}", %{yaml: "unknown_key: value\n"})
      assert %{"error" => _} = json_response(conn, 422)
    end

    test "returns 422 when YAML references an unregistered slot", %{conn: conn, user: user} do
      {_container, morning, _gym} = seed_template(user.id)
      Repo.delete_all(Sheetwork.Schema.SlotTrack)

      yaml = "routine: Morning\nitems:\n  - insert: ghost_slot\n"
      conn = put(conn, ~p"/api/template/routines/#{morning.id}", %{yaml: yaml})
      assert %{"error" => msg} = json_response(conn, 422)
      assert msg =~ "ghost_slot"
    end

    test "accepts YAML with a registered slot", %{conn: conn, user: user} do
      {_container, morning, _gym} = seed_template(user.id)
      Repo.delete_all(Sheetwork.Schema.SlotTrack)
      Repo.insert!(%Sheetwork.Schema.SlotTrack{name: "errands", scope: "day", user_id: user.id})

      yaml = "routine: Morning\nitems:\n  - insert: errands\n"
      conn = put(conn, ~p"/api/template/routines/#{morning.id}", %{yaml: yaml})
      assert json_response(conn, 200)
    end

    test "returns 404 for unknown id", %{conn: conn, user: user} do
      seed_template(user.id)
      conn = put(conn, ~p"/api/template/routines/999999", %{yaml: "routine: X\n"})
      assert json_response(conn, 404)
    end

    # ── Structure validation ────────────────────────────────────────────────────

    test "rejects unknown top-level key in routine", %{conn: conn, user: user} do
      {_container, morning, _gym} = seed_template(user.id)
      yaml = "routine: Morning\ninsertttt: asdf\nitems:\n  - Wake up\n"
      conn = put(conn, ~p"/api/template/routines/#{morning.id}", %{yaml: yaml})
      assert %{"error" => msg} = json_response(conn, 422)
      assert msg =~ "insertttt"
    end

    test "rejects unknown top-level key in hint_block", %{conn: conn, user: user} do
      {_container, morning, _gym} = seed_template(user.id)
      yaml = "hint_block: Tips\ninsert: foo\nhints:\n  - Meditate\n"
      conn = put(conn, ~p"/api/template/routines/#{morning.id}", %{yaml: yaml})
      assert %{"error" => msg} = json_response(conn, 422)
      assert msg =~ "insert"
    end

    test "rejects unknown key inside an item map", %{conn: conn, user: user} do
      {_container, morning, _gym} = seed_template(user.id)
      yaml = "routine: Morning\nitems:\n  - text: Wake up\n    garbage: true\n"
      conn = put(conn, ~p"/api/template/routines/#{morning.id}", %{yaml: yaml})
      assert %{"error" => msg} = json_response(conn, 422)
      assert msg =~ "garbage"
    end

    test "rejects unknown key inside a hints item", %{conn: conn, user: user} do
      {_container, morning, _gym} = seed_template(user.id)
      yaml = "hint_block: Tips\nhints:\n  - text: Meditate\n    bogus: yes\n"
      conn = put(conn, ~p"/api/template/routines/#{morning.id}", %{yaml: yaml})
      assert %{"error" => msg} = json_response(conn, 422)
      assert msg =~ "bogus"
    end

    test "rejects unknown key inside a nested item", %{conn: conn, user: user} do
      {_container, morning, _gym} = seed_template(user.id)
      yaml = "routine: Morning\nitems:\n  - text: Group\n    items:\n      - text: Sub\n        weird: true\n"
      conn = put(conn, ~p"/api/template/routines/#{morning.id}", %{yaml: yaml})
      assert %{"error" => msg} = json_response(conn, 422)
      assert msg =~ "weird"
    end

    test "rejects unrecognised map shape in items list", %{conn: conn, user: user} do
      {_container, morning, _gym} = seed_template(user.id)
      yaml = "routine: Morning\nitems:\n  - unknown_key: value\n"
      conn = put(conn, ~p"/api/template/routines/#{morning.id}", %{yaml: yaml})
      assert %{"error" => _} = json_response(conn, 422)
    end
  end

  # ── PUT /api/template/routines/:id/position ──────────────────────────────────

  describe "reposition" do
    test "reorders routines correctly", %{conn: conn, user: user} do
      {container, _morning, gym} = seed_template(user.id)

      conn = put(conn, ~p"/api/template/routines/#{gym.id}/position", %{position: 1})
      assert %{"ok" => true} = json_response(conn, 200)

      tasks =
        Repo.all(
          from t in Task,
            where: t.container_id == ^container.id and is_nil(t.parent_id),
            order_by: t.order_key
        )

      assert hd(tasks).text == "Gym"
      assert List.last(tasks).text == "Morning"
    end

    test "creates a snapshot after reposition", %{conn: conn, user: user} do
      {_container, _morning, gym} = seed_template(user.id)
      put(conn, ~p"/api/template/routines/#{gym.id}/position", %{position: 1})

      count = Repo.aggregate(RoutineTemplateSnapshot, :count)
      assert count >= 1

      snap = Repo.one!(from s in RoutineTemplateSnapshot, order_by: [desc: s.inserted_at], limit: 1)
      assert snap.valid_from == Date.utc_today() |> Date.add(1)
    end

    test "broadcasts template change on success", %{conn: conn, user: user} do
      {_container, _morning, gym} = seed_template(user.id)
      Phoenix.PubSub.subscribe(Sheetwork.PubSub, "worksheets:changed")
      put(conn, ~p"/api/template/routines/#{gym.id}/position", %{position: 1})
      assert_receive %{path: "template"}, 500
    end

    test "returns 404 for unknown id", %{conn: conn, user: user} do
      seed_template(user.id)
      conn = put(conn, ~p"/api/template/routines/999999/position", %{position: 1})
      assert json_response(conn, 404)
    end
  end

  # ── POST /api/template/routines ───────────────────────────────────────────────

  describe "create" do
    test "creates a new routine and snapshot", %{conn: conn, user: user} do
      seed_template(user.id)
      conn = post(conn, ~p"/api/template/routines", %{name: "Lunch"})
      result = json_response(conn, 201)
      assert result["name"] == "Lunch"

      count = Repo.aggregate(RoutineTemplateSnapshot, :count)
      assert count >= 1
    end
  end

  # ── DELETE /api/template/routines/:id ────────────────────────────────────────

  describe "delete" do
    test "deletes a routine and creates a snapshot", %{conn: conn, user: user} do
      {_container, morning, _gym} = seed_template(user.id)
      conn = delete(conn, ~p"/api/template/routines/#{morning.id}")
      assert %{"ok" => true} = json_response(conn, 200)

      count = Repo.aggregate(RoutineTemplateSnapshot, :count)
      assert count >= 1
    end
  end

  # ── GET /api/template/snapshots ──────────────────────────────────────────────

  describe "snapshots" do
    test "returns empty map for no dates", %{conn: conn, user: user} do
      seed_template(user.id)
      conn = get(conn, ~p"/api/template/snapshots")
      assert %{} = json_response(conn, 200)
    end

    test "returns routines for past date from snapshot", %{conn: conn, user: user} do
      seed_template(user.id)
      template = Repo.get_by!(RoutineTemplate, user_id: user.id)

      past = Date.add(Date.utc_today(), -3)
      date_str = Date.to_iso8601(past)

      Repo.insert!(%RoutineTemplateSnapshot{
        routine_template_id: template.id,
        valid_from: past,
        snapshot: [
          %{
            "id" => 99,
            "name" => "Historic Routine",
            "kind" => "routine",
            "position" => 0,
            "only_tags" => [],
            "except_tags" => [],
            "separator" => nil,
            "tasks" => []
          }
        ]
      })

      conn = get(conn, ~p"/api/template/snapshots?dates[]=#{date_str}")
      result = json_response(conn, 200)

      assert Map.has_key?(result, date_str)
      routines = result[date_str]
      assert is_list(routines)
      assert Enum.any?(routines, &(&1["name"] == "Historic Routine"))
    end

    test "returns live template for today when no snapshot exists", %{conn: conn, user: user} do
      seed_template(user.id)
      today_str = Date.to_iso8601(Date.utc_today())

      conn = get(conn, ~p"/api/template/snapshots?dates[]=#{today_str}")
      result = json_response(conn, 200)

      assert Map.has_key?(result, today_str)
      routines = result[today_str]
      assert is_list(routines)
      names = Enum.map(routines, & &1["name"])
      assert "Morning" in names
    end

    test "returns live template for past date when no snapshot exists", %{conn: conn, user: user} do
      seed_template(user.id)
      past_str = Date.to_iso8601(Date.add(Date.utc_today(), -5))

      conn = get(conn, ~p"/api/template/snapshots?dates[]=#{past_str}")
      result = json_response(conn, 200)

      assert Map.has_key?(result, past_str)
      routines = result[past_str]
      assert is_list(routines)
      names = Enum.map(routines, & &1["name"])
      assert "Morning" in names
    end
  end
end
