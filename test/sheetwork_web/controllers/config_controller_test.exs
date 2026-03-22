defmodule SheetworkWeb.Api.ConfigControllerTest do
  use SheetworkWeb.ConnCase, async: false

  alias Sheetwork.Repo
  alias Sheetwork.Schema.SlotTrack

  defp insert_track!(attrs) do
    Repo.insert!(struct(SlotTrack, Map.merge(%{scope: "day", tags: [], offers: [], important: false}, attrs)))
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
      insert_track!(%{name: "errands", display_name: "Errands", scope: "week", tags: ["errands"], important: true})

      conn = get(conn, "/api/slot-registry")
      reg = json_response(conn, 200)["slot_registry"]

      assert reg["shibuya_am"]["label"] == "Shibuya AM"
      assert reg["shibuya_am"]["scope"] == "day"
      assert reg["shibuya_am"]["offers"] == ["in-shibuya", "morning"]

      assert reg["errands"]["label"] == "Errands"
      assert reg["errands"]["scope"] == "week"
      assert reg["errands"]["tags"] == ["errands"]
      assert reg["errands"]["important"] == true
    end

    test "returns target when set", %{conn: conn} do
      Repo.delete_all(SlotTrack)
      insert_track!(%{name: "chores", display_name: "Chores", scope: "week", tags: ["chores"], target: "2-8"})

      conn = get(conn, "/api/slot-registry")
      reg = json_response(conn, 200)["slot_registry"]

      assert reg["chores"]["target"] == "2-8"
    end

    test "omits target key when target is nil", %{conn: conn} do
      Repo.delete_all(SlotTrack)
      insert_track!(%{name: "outings", display_name: "Outings", scope: "day"})

      conn = get(conn, "/api/slot-registry")
      reg = json_response(conn, 200)["slot_registry"]

      refute Map.has_key?(reg["outings"], "target")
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

    test "updates tags, target, important", %{conn: conn} do
      Repo.delete_all(SlotTrack)
      insert_track!(%{name: "errands", scope: "week"})

      conn = put(conn, "/api/slot-registry", %{
        slot_registry: %{errands: %{label: "Errands", scope: "week", tags: ["errands"], target: "3-5", important: true}}
      })
      assert json_response(conn, 200)["ok"] == true

      track = Repo.get_by!(SlotTrack, name: "errands")
      assert track.display_name == "Errands"
      assert track.tags == ["errands"]
      assert track.target == "3-5"
      assert track.important == true
    end

    test "silently ignores names not in slot_tracks", %{conn: conn} do
      Repo.delete_all(SlotTrack)

      conn = put(conn, "/api/slot-registry", %{
        slot_registry: %{nonexistent: %{label: "Ghost", scope: "day"}}
      })
      assert json_response(conn, 200)["ok"] == true
    end

    test "does not overwrite fields with nil when key absent from payload", %{conn: conn} do
      Repo.delete_all(SlotTrack)
      insert_track!(%{name: "morning_tasks", display_name: "Morning Tasks", scope: "day", offers: ["at-home"]})

      # Only send label — scope and offers absent
      conn = put(conn, "/api/slot-registry", %{
        slot_registry: %{morning_tasks: %{label: "Morning Tasks Updated"}}
      })
      assert json_response(conn, 200)["ok"] == true

      track = Repo.get_by!(SlotTrack, name: "morning_tasks")
      assert track.display_name == "Morning Tasks Updated"
      assert track.offers == ["at-home"]  # unchanged
    end
  end

  # ── GET /api/default-slot-targets ─────────────────────────────────────────────

  describe "GET /api/default-slot-targets" do
    test "returns tags, target, important for each slot_track", %{conn: conn} do
      Repo.delete_all(SlotTrack)
      insert_track!(%{name: "chores", scope: "week", tags: ["chores"], target: "2-8"})
      insert_track!(%{name: "dance-practice", scope: "week", tags: ["dance-practice"], target: "1", important: true})

      conn = get(conn, "/api/default-slot-targets")
      targets = json_response(conn, 200)["default_slot_targets"]

      assert targets["chores"]["tags"] == ["chores"]
      assert targets["chores"]["target"] == "2-8"
      assert targets["chores"]["important"] == false

      assert targets["dance-practice"]["important"] == true
    end

    test "omits target key when nil", %{conn: conn} do
      Repo.delete_all(SlotTrack)
      insert_track!(%{name: "inbox", scope: "week"})

      conn = get(conn, "/api/default-slot-targets")
      targets = json_response(conn, 200)["default_slot_targets"]

      refute Map.has_key?(targets["inbox"], "target")
    end
  end

  # ── PUT /api/default-slot-targets ─────────────────────────────────────────────

  describe "PUT /api/default-slot-targets" do
    test "updates tags, target, important", %{conn: conn} do
      Repo.delete_all(SlotTrack)
      insert_track!(%{name: "japanese", scope: "week"})

      conn = put(conn, "/api/default-slot-targets", %{
        default_slot_targets: %{japanese: %{tags: ["japanese"], important: true}}
      })
      assert json_response(conn, 200)["ok"] == true

      track = Repo.get_by!(SlotTrack, name: "japanese")
      assert track.tags == ["japanese"]
      assert track.important == true
    end

    test "updates target as string", %{conn: conn} do
      Repo.delete_all(SlotTrack)
      insert_track!(%{name: "chores", scope: "week"})

      conn = put(conn, "/api/default-slot-targets", %{
        default_slot_targets: %{chores: %{tags: ["chores"], target: "2-8"}}
      })
      assert json_response(conn, 200)["ok"] == true

      assert Repo.get_by!(SlotTrack, name: "chores").target == "2-8"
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
