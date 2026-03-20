defmodule SheetworkWeb.Api.TemplateRoutineControllerTest do
  use SheetworkWeb.ConnCase, async: false

  import Ecto.Query

  alias Sheetwork.Repo
  alias Sheetwork.Importer
  alias Sheetwork.Schema.{Container, Task, RoutineTemplate}

  # ── Helpers ──────────────────────────────────────────────────────────────────

  defp seed_template do
    {:ok, container} = Repo.insert(%Container{kind: "routine_template", name: "routine_template"})
    Repo.delete_all(RoutineTemplate)
    {:ok, _} = Repo.insert(%RoutineTemplate{container_id: container.id})

    {:ok, morning} =
      Repo.insert(%Task{
        kind: :routine,
        text: "Morning",
        container_id: container.id,
        order_key: Importer.order_key(1),
        only_tags: ["weekday"],
        except_tags: [],
        only_insert: []
      })

    Repo.insert!(%Task{
      kind: :item,
      text: "Wake up",
      container_id: container.id,
      parent_id: morning.id,
      order_key: Importer.order_key(1),
      only_tags: [],
      except_tags: [],
      only_insert: []
    })

    {:ok, gym} =
      Repo.insert(%Task{
        kind: :routine,
        text: "Gym",
        container_id: container.id,
        order_key: Importer.order_key(2),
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

    test "returns all root routines with yaml and items", %{conn: conn} do
      seed_template()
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

    test "yaml field contains items list", %{conn: conn} do
      seed_template()
      conn = get(conn, ~p"/api/template")
      %{"routines" => routines} = json_response(conn, 200)
      morning = Enum.find(routines, &(&1["name"] == "Morning"))
      assert morning["yaml"] =~ "Wake up"
    end
  end

  # ── PUT /api/template/routines/:id ───────────────────────────────────────────

  describe "update" do
    test "updates name and replaces children from valid YAML", %{conn: conn} do
      {_container, morning, _gym} = seed_template()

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

      # Old child gone, new children present
      old_children = Repo.all(from t in Task, where: t.parent_id == ^morning.id)
      texts = Enum.map(old_children, & &1.text)
      assert "Shower" in texts
      assert "Breakfast" in texts
      refute "Wake up" in texts
    end

    test "can change kind from routine to hint_block", %{conn: conn} do
      {_container, morning, _gym} = seed_template()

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

    test "returns 422 for YAML missing routine key", %{conn: conn} do
      {_container, morning, _gym} = seed_template()

      # Valid YAML but has neither routine: nor hint_block: key
      conn = put(conn, ~p"/api/template/routines/#{morning.id}", %{yaml: "unknown_key: value\n"})
      assert %{"error" => _} = json_response(conn, 422)
    end

    test "returns 404 for unknown id", %{conn: conn} do
      seed_template()
      conn = put(conn, ~p"/api/template/routines/999999", %{yaml: "routine: X\n"})
      assert json_response(conn, 404)
    end
  end

  # ── PUT /api/template/routines/:id/position ──────────────────────────────────

  describe "reposition" do
    test "reorders routines correctly", %{conn: conn} do
      {container, _morning, gym} = seed_template()

      # Move Gym (position 2) to position 1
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

    test "returns 404 for unknown id", %{conn: conn} do
      seed_template()
      conn = put(conn, ~p"/api/template/routines/999999/position", %{position: 1})
      assert json_response(conn, 404)
    end
  end
end
