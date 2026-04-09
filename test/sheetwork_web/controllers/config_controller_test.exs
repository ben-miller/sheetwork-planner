defmodule SheetworkWeb.Api.ConfigControllerTest do
  use SheetworkWeb.ConnCase, async: false

  alias Sheetwork.Repo
  alias Sheetwork.Schema.{SlotTrack, SchedulingTarget, AppSetting, Task, Container}

  defp insert_track!(attrs) do
    Repo.insert!(struct(SlotTrack, Map.merge(%{scope: "day", offers: []}, attrs)))
  end

  defp insert_target!(attrs) do
    Repo.insert!(struct(SchedulingTarget, attrs))
  end

  # ── GET /api/slot-registry ────────────────────────────────────────────────────

  describe "GET /api/slot-registry" do
    test "returns empty map when no slot_tracks exist", %{conn: conn} do
      Repo.delete_all(SlotTrack)
      conn = get(conn, "/api/slot-registry")
      assert json_response(conn, 200)["slot_registry"] == %{}
    end

    test "returns label, scope, offers for each slot_track", %{conn: conn} do
      Repo.delete_all(SlotTrack)
      insert_track!(%{name: "shibuya_am", display_name: "Shibuya AM", scope: "day", offers: ["in-shibuya", "morning"]})
      insert_track!(%{name: "inbox", display_name: "Inbox", scope: "week"})

      conn = get(conn, "/api/slot-registry")
      reg = json_response(conn, 200)["slot_registry"]

      assert reg["shibuya_am"]["label"] == "Shibuya AM"
      assert reg["shibuya_am"]["scope"] == "day"
      assert reg["shibuya_am"]["offers"] == ["in-shibuya", "morning"]

      assert reg["inbox"]["label"] == "Inbox"
      assert reg["inbox"]["scope"] == "week"
    end

    test "omits target and tags (those belong to scheduling_targets)", %{conn: conn} do
      Repo.delete_all(SlotTrack)
      insert_track!(%{name: "outings", display_name: "Outings", scope: "day"})

      conn = get(conn, "/api/slot-registry")
      reg = json_response(conn, 200)["slot_registry"]

      refute Map.has_key?(reg["outings"], "target")
      refute Map.has_key?(reg["outings"], "tags")
      refute Map.has_key?(reg["outings"], "important")
    end

    test "returns nil label when display_name not set", %{conn: conn} do
      Repo.delete_all(SlotTrack)
      insert_track!(%{name: "lunch", scope: "day"})

      conn = get(conn, "/api/slot-registry")
      reg = json_response(conn, 200)["slot_registry"]

      assert reg["lunch"]["label"] == nil
    end
  end

  # ── PUT /api/slot-registry ────────────────────────────────────────────────────

  describe "PUT /api/slot-registry" do
    test "updates display_name (label) on matching slot_track", %{conn: conn} do
      Repo.delete_all(SlotTrack)
      insert_track!(%{name: "at_gym", scope: "day"})

      conn = put(conn, "/api/slot-registry", %{
        slot_registry: %{at_gym: %{label: "At Gym", scope: "day", offers: ["at-gym"]}}
      })
      assert json_response(conn, 200)["ok"] == true

      track = Repo.get_by!(SlotTrack, name: "at_gym")
      assert track.display_name == "At Gym"
      assert track.scope == "day"
      assert track.offers == ["at-gym"]
    end

    test "returns 422 when label is blank", %{conn: conn} do
      Repo.delete_all(SlotTrack)
      insert_track!(%{name: "morning_tasks", scope: "day"})

      conn = put(conn, "/api/slot-registry", %{
        slot_registry: %{morning_tasks: %{label: "", scope: "day"}}
      })
      assert json_response(conn, 422)["error"] =~ "label required"
    end

    test "creates new slot_track when name does not exist", %{conn: conn} do
      Repo.delete_all(SlotTrack)

      conn = put(conn, "/api/slot-registry", %{
        slot_registry: %{new_slot: %{label: "New Slot", scope: "day", offers: ["at-home"]}}
      })
      assert json_response(conn, 200)["ok"] == true

      track = Repo.get_by!(SlotTrack, name: "new_slot")
      assert track.display_name == "New Slot"
      assert track.scope == "day"
      assert track.offers == ["at-home"]
    end

    test "creates insertion containers for existing days when new slot_track is added", %{conn: conn} do
      import Ecto.Query
      alias Sheetwork.Schema.{Week, Container, Day}

      Repo.delete_all(SlotTrack)
      Repo.delete_all(Week)

      {:ok, week} = Repo.insert(%Week{start_date: ~D[2026-03-17], end_date: ~D[2026-03-23]})
      {:ok, tags_container} = Repo.insert(%Container{kind: "day_tags"})
      {:ok, inbox_container} = Repo.insert(%Container{kind: "day_inbox"})
      {:ok, day} = Repo.insert(%Sheetwork.Schema.Day{date: ~D[2026-03-17], day_of_week: 1, week_id: week.id, day_tags_container_id: tags_container.id, day_inbox_container_id: inbox_container.id})

      conn = put(conn, "/api/slot-registry", %{
        slot_registry: %{cook_dinner: %{label: "Cook Dinner", scope: "day"}}
      })
      assert json_response(conn, 200)["ok"] == true

      track = Repo.get_by!(SlotTrack, name: "cook_dinner")
      containers = Repo.all(from c in Container, where: c.kind == "insertion" and c.slot_track_id == ^track.id)
      assert Enum.any?(containers, &(&1.day_id == day.id))
    end

    test "does NOT delete slot_track omitted from payload", %{conn: conn} do
      Repo.delete_all(SlotTrack)
      insert_track!(%{name: "keep_me", display_name: "Keep Me", scope: "day"})
      insert_track!(%{name: "also_keep", display_name: "Also Keep", scope: "day"})

      conn = put(conn, "/api/slot-registry", %{
        slot_registry: %{keep_me: %{label: "Keep Me", scope: "day"}}
      })
      assert json_response(conn, 200)["ok"] == true

      # Both tracks survive — PUT only updates/creates, never deletes
      assert Repo.get_by(SlotTrack, name: "keep_me")
      assert Repo.get_by(SlotTrack, name: "also_keep")
    end

    test "does not overwrite fields with nil when key absent from payload", %{conn: conn} do
      Repo.delete_all(SlotTrack)
      insert_track!(%{name: "morning_tasks", display_name: "Morning Tasks", scope: "day", offers: ["at-home"]})

      conn = put(conn, "/api/slot-registry", %{
        slot_registry: %{morning_tasks: %{label: "Morning Tasks Updated"}}
      })
      assert json_response(conn, 200)["ok"] == true

      track = Repo.get_by!(SlotTrack, name: "morning_tasks")
      assert track.display_name == "Morning Tasks Updated"
      assert track.offers == ["at-home"]  # unchanged
    end
  end

  # ── DELETE /api/slot-registry/:name ──────────────────────────────────────────

  describe "DELETE /api/slot-registry/:name" do
    test "deletes the named slot_track", %{conn: conn} do
      Repo.delete_all(SlotTrack)
      insert_track!(%{name: "going_away", display_name: "Going Away", scope: "day"})

      conn = delete(conn, "/api/slot-registry/going_away")
      assert json_response(conn, 200)["ok"] == true

      refute Repo.get_by(SlotTrack, name: "going_away")
    end

    test "does not affect other slot_tracks", %{conn: conn} do
      Repo.delete_all(SlotTrack)
      insert_track!(%{name: "going_away", display_name: "Going Away", scope: "day"})
      insert_track!(%{name: "staying", display_name: "Staying", scope: "day"})

      conn = delete(conn, "/api/slot-registry/going_away")
      assert json_response(conn, 200)["ok"] == true

      assert Repo.get_by(SlotTrack, name: "staying")
    end

    test "cascade deletes containers and tasks belonging to the track", %{conn: conn} do
      import Ecto.Query
      alias Sheetwork.Schema.{Week, Day, Container, Task}

      Repo.delete_all(SlotTrack)
      Repo.delete_all(Week)

      track = insert_track!(%{name: "going_away", display_name: "Going Away", scope: "day"})
      {:ok, week} = Repo.insert(%Week{start_date: ~D[2026-03-17], end_date: ~D[2026-03-23]})
      {:ok, tags_container} = Repo.insert(%Container{kind: "day_tags"})
      {:ok, inbox_container} = Repo.insert(%Container{kind: "day_inbox"})
      {:ok, day} = Repo.insert(%Day{date: ~D[2026-03-17], day_of_week: 1, week_id: week.id, day_tags_container_id: tags_container.id, day_inbox_container_id: inbox_container.id})
      {:ok, ins} = Repo.insert(%Container{kind: "insertion", slot_track_id: track.id, day_id: day.id})
      Repo.insert!(%Task{kind: :item, text: "Some task", container_id: ins.id, order_key: "000001", only_tags: [], except_tags: [], only_insert: []})

      conn = delete(conn, "/api/slot-registry/going_away")
      assert json_response(conn, 200)["ok"] == true

      refute Repo.get_by(SlotTrack, name: "going_away")
      refute Repo.get(Container, ins.id)
      assert Repo.all(from t in Task, where: t.container_id == ^ins.id) == []
    end

    test "returns 404 for unknown slot_track", %{conn: conn} do
      Repo.delete_all(SlotTrack)

      conn = delete(conn, "/api/slot-registry/nonexistent")
      assert json_response(conn, 404)["error"] == "not found"
    end
  end

  # ── GET /api/default-slot-targets ─────────────────────────────────────────────

  describe "GET /api/default-slot-targets" do
    test "returns label and target for each scheduling_target", %{conn: conn} do
      Repo.delete_all(SchedulingTarget)
      insert_target!(%{name: "chores", display_name: "Chores", target: "2-8"})
      insert_target!(%{name: "dance-practice", display_name: "Dance Practice", target: "1"})

      conn = get(conn, "/api/default-slot-targets")
      targets = json_response(conn, 200)["default_slot_targets"]

      assert targets["chores"]["label"] == "Chores"
      assert targets["chores"]["target"] == "2-8"
      assert targets["dance-practice"]["label"] == "Dance Practice"
    end

    test "omits target key when nil", %{conn: conn} do
      Repo.delete_all(SchedulingTarget)
      insert_target!(%{name: "inbox"})

      conn = get(conn, "/api/default-slot-targets")
      targets = json_response(conn, 200)["default_slot_targets"]

      refute Map.has_key?(targets["inbox"], "target")
    end
  end

  # ── PUT /api/default-slot-targets ─────────────────────────────────────────────

  describe "PUT /api/default-slot-targets" do
    test "updates label", %{conn: conn} do
      Repo.delete_all(SchedulingTarget)
      insert_target!(%{name: "japanese"})

      conn = put(conn, "/api/default-slot-targets", %{
        default_slot_targets: %{japanese: %{label: "Japanese Study"}}
      })
      assert json_response(conn, 200)["ok"] == true

      assert Repo.get_by!(SchedulingTarget, name: "japanese").display_name == "Japanese Study"
    end

    test "updates target as string", %{conn: conn} do
      Repo.delete_all(SchedulingTarget)
      insert_target!(%{name: "chores"})

      conn = put(conn, "/api/default-slot-targets", %{
        default_slot_targets: %{chores: %{label: "Chores", target: "2-8"}}
      })
      assert json_response(conn, 200)["ok"] == true

      assert Repo.get_by!(SchedulingTarget, name: "chores").target == "2-8"
    end
  end

  # ── GET /api/app-settings ─────────────────────────────────────────────────────

  describe "GET /api/app-settings" do
    test "returns empty map when no settings exist", %{conn: conn} do
      Repo.delete_all(AppSetting)
      conn = get(conn, "/api/app-settings")
      assert json_response(conn, 200)["app_settings"] == %{}
    end

    test "returns all stored key-value pairs", %{conn: conn} do
      Repo.delete_all(AppSetting)
      Repo.insert!(%AppSetting{key: "routine_freeze_today", value: "true"})

      conn = get(conn, "/api/app-settings")
      settings = json_response(conn, 200)["app_settings"]

      assert settings["routine_freeze_today"] == "true"
    end
  end

  # ── PUT /api/app-settings ─────────────────────────────────────────────────────

  describe "PUT /api/app-settings" do
    test "creates a new setting", %{conn: conn} do
      Repo.delete_all(AppSetting)

      conn = put(conn, "/api/app-settings", %{app_settings: %{routine_freeze_today: "false"}})
      assert json_response(conn, 200)["ok"] == true

      assert Repo.get_by!(AppSetting, key: "routine_freeze_today").value == "false"
    end

    test "updates an existing setting", %{conn: conn} do
      Repo.delete_all(AppSetting)
      Repo.insert!(%AppSetting{key: "routine_freeze_today", value: "true"})

      conn = put(conn, "/api/app-settings", %{app_settings: %{routine_freeze_today: "false"}})
      assert json_response(conn, 200)["ok"] == true

      assert Repo.get_by!(AppSetting, key: "routine_freeze_today").value == "false"
    end

    test "PUT then GET round-trip", %{conn: conn} do
      Repo.delete_all(AppSetting)

      put(conn, "/api/app-settings", %{app_settings: %{routine_freeze_today: "true"}})

      conn2 = get(build_conn(), "/api/app-settings")
      assert json_response(conn2, 200)["app_settings"]["routine_freeze_today"] == "true"
    end
  end

  # ── GET /api/tags ─────────────────────────────────────────────────────────────

  describe "GET /api/tags" do
    defp insert_task!(only_tags, except_tags) do
      {:ok, container} = Repo.insert(%Container{kind: "routine_template"})
      Repo.insert!(%Task{
        kind: :item,
        text: "test",
        container_id: container.id,
        order_key: "000001",
        only_tags: only_tags,
        except_tags: except_tags,
        only_insert: []
      })
    end

    test "returns distinct tags from only_tags and except_tags across all tasks", %{conn: conn} do
      Repo.delete_all(Task)
      insert_task!(["gym", "commute"], ["easy-morning"])
      insert_task!(["gym", "reflection"], [])

      conn = get(conn, "/api/tags")
      tags = json_response(conn, 200)["tags"]

      assert "gym" in tags
      assert "commute" in tags
      assert "easy-morning" in tags
      assert "reflection" in tags
      assert tags == Enum.sort(tags)
      assert Enum.uniq(tags) == tags
    end

    test "returns empty list when no tasks exist", %{conn: conn} do
      Repo.delete_all(Task)
      conn = get(conn, "/api/tags")
      assert json_response(conn, 200)["tags"] == []
    end
  end

  # ── slot_registry round-trip ──────────────────────────────────────────────────

  describe "slot_registry round-trip" do
    test "PUT then GET returns updated values", %{conn: conn} do
      Repo.delete_all(SlotTrack)
      insert_track!(%{name: "kichijoji_am", scope: "day"})

      put(conn, "/api/slot-registry", %{
        slot_registry: %{
          kichijoji_am: %{label: "Kichijoji AM", scope: "day", offers: ["in-kichijoji", "morning"]}
        }
      })

      conn2 = get(build_conn(), "/api/slot-registry")
      reg = json_response(conn2, 200)["slot_registry"]

      assert reg["kichijoji_am"]["label"] == "Kichijoji AM"
      assert reg["kichijoji_am"]["offers"] == ["in-kichijoji", "morning"]
    end
  end
end
