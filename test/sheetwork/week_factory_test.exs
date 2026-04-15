defmodule Sheetwork.WeekFactoryTest do
  use Sheetwork.DataCase, async: false

  import Ecto.Query

  alias Sheetwork.{Repo, WeekFactory}
  alias Sheetwork.Schema.{Week, Day, DefaultDayTag, SlotTrack, ContextTag, Container}
  alias SheetworkWeb.WeekSerializer
  alias Sheetwork.AccountsFixtures

  setup do
    user = AccountsFixtures.user_fixture()
    %{user: user}
  end

  # ── virtual_week/2 ────────────────────────────────────────────────────────────

  describe "virtual_week/2" do
    test "returns a %Week{} struct with nil id and correct dates", %{user: user} do
      week = WeekFactory.virtual_week(user.id, ~D[2026-05-04])
      assert %Week{id: nil, start_date: ~D[2026-05-04], end_date: ~D[2026-05-10]} = week
    end

    test "has 7 days with nil ids and correct dates", %{user: user} do
      week = WeekFactory.virtual_week(user.id, ~D[2026-05-04])
      assert length(week.days) == 7
      assert Enum.all?(week.days, &is_nil(&1.id))
      dates = Enum.map(week.days, & &1.date)
      assert ~D[2026-05-04] in dates
      assert ~D[2026-05-10] in dates
    end

    test "days have tags_customized: false", %{user: user} do
      week = WeekFactory.virtual_week(user.id, ~D[2026-05-04])
      assert Enum.all?(week.days, &(&1.tags_customized == false))
    end

    test "days are populated with default day tags", %{user: user} do
      Repo.delete_all(DefaultDayTag)
      monday_tag = Repo.insert!(%ContextTag{name: "virtual-test-tag"})
      Repo.insert!(%DefaultDayTag{day_of_week: 1, tag_name: "virtual-test-tag"})

      week = WeekFactory.virtual_week(user.id, ~D[2026-05-04])
      monday = Enum.find(week.days, &(&1.day_of_week == 1))
      assert Enum.any?(monday.context_tags, &(&1.id == monday_tag.id))
    end

    test "days include insertion containers for day-scope slot tracks", %{user: user} do
      Repo.delete_all(SlotTrack)
      Repo.insert!(%SlotTrack{name: "errands", scope: "day", offers: [], user_id: user.id})

      week = WeekFactory.virtual_week(user.id, ~D[2026-05-04])
      day = hd(week.days)
      assert Enum.any?(day.insertion_containers, &(&1.slot_track.name == "errands"))
      assert Enum.all?(day.insertion_containers, &is_nil(&1.id))
    end

    test "days have empty day_tags_container and day_inbox_container with nil ids", %{user: user} do
      week = WeekFactory.virtual_week(user.id, ~D[2026-05-04])
      day = hd(week.days)
      assert %Container{id: nil, tasks: []} = day.day_tags_container
      assert %Container{id: nil, tasks: []} = day.day_inbox_container
    end

    test "can be serialized by WeekSerializer.week_json/2 without DB week", %{user: user} do
      Repo.delete_all(Week)
      Repo.delete_all(SlotTrack)
      Repo.insert!(%SlotTrack{name: "errands", scope: "day", offers: [], user_id: user.id})

      week = WeekFactory.virtual_week(user.id, ~D[2026-05-04])
      result = WeekSerializer.week_json(user.id, week)

      assert result.id == nil
      assert result.start_date == "2026-05-04"
      assert result.end_date == "2026-05-10"
      assert length(result.days) == 7
      assert Enum.all?(result.days, &(&1.tags_customized == false))
    end
  end

  # ── tags_customized default in create/2 ───────────────────────────────────────

  describe "create/2 tags_customized" do
    test "new days are created with tags_customized: false", %{user: user} do
      {:ok, _week} = WeekFactory.create(user.id, ~D[2026-03-02])
      days = Repo.all(from d in Day, where: d.week_id in subquery(
        from w in Week, where: w.start_date == ^~D[2026-03-02] and w.user_id == ^user.id, select: w.id
      ))
      assert Enum.all?(days, &(&1.tags_customized == false))
    end
  end
end
