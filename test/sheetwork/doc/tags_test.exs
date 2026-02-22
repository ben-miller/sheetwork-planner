defmodule Sheetwork.Doc.TagsTest do
  use ExUnit.Case, async: true

  alias Sheetwork.Doc.Tags

  # ── compute_day_tags ────────────────────────────────────────────────────────

  describe "compute_day_tags/2" do
    test "adds weekday abbrev + weekday for Monday" do
      date = ~D[2026-02-09]  # Monday
      tags = Tags.compute_day_tags(date, %{})
      assert "mon" in tags
      assert "weekday" in tags
      refute "weekend" in tags
    end

    test "adds weekend tag for Saturday" do
      date = ~D[2026-02-14]  # Saturday
      tags = Tags.compute_day_tags(date, %{})
      assert "sat" in tags
      assert "weekend" in tags
      refute "weekday" in tags
    end

    test "merges custom tags from array-form config" do
      date = ~D[2026-02-09]  # Monday
      config = %{"mon" => ["class", "gym"]}
      tags = Tags.compute_day_tags(date, config)
      assert "class" in tags
      assert "gym" in tags
    end

    test "merges custom tags from dict-form config" do
      date = ~D[2026-02-09]  # Monday
      config = %{"mon" => %{"tags" => ["class"], "errands" => ["Kaldi"]}}
      tags = Tags.compute_day_tags(date, config)
      assert "class" in tags
    end

    test "does not duplicate tags" do
      date = ~D[2026-02-09]
      config = %{"mon" => ["mon"]}  # duplicate of auto-tag
      tags = Tags.compute_day_tags(date, config)
      assert Enum.count(tags, &(&1 == "mon")) == 1
    end
  end

  # ── compute_day_inserts ─────────────────────────────────────────────────────

  describe "compute_day_inserts/2" do
    test "returns empty map for array-form config" do
      date = ~D[2026-02-09]
      config = %{"mon" => ["class"]}
      assert Tags.compute_day_inserts(date, config) == %{}
    end

    test "returns named lists from dict-form config, excluding 'tags'" do
      date = ~D[2026-02-09]
      config = %{"mon" => %{"tags" => ["class"], "errands" => ["Kaldi", "Costco"]}}
      inserts = Tags.compute_day_inserts(date, config)
      assert inserts == %{"errands" => ["Kaldi", "Costco"]}
    end

    test "returns empty map for missing day" do
      date = ~D[2026-02-09]
      assert Tags.compute_day_inserts(date, %{}) == %{}
    end
  end

  # ── expand_inserts ──────────────────────────────────────────────────────────

  describe "expand_inserts/2" do
    test "flat splice: replaces insert marker with list items" do
      items = [%{"insert" => "chores"}]
      inserts = %{"chores" => ["Vacuum", "Laundry"]}
      assert Tags.expand_inserts(items, inserts) == ["Vacuum", "Laundry"]
    end

    test "flat splice: removes marker when list is missing" do
      items = [%{"insert" => "missing"}]
      assert Tags.expand_inserts(items, %{}) == []
    end

    test "flat splice: uses default when list is missing" do
      items = [%{"insert" => "missing", "default" => "Breakfast"}]
      assert Tags.expand_inserts(items, %{}) == ["Breakfast"]
    end

    test "flat splice: uses array default when list is missing" do
      items = [%{"insert" => "missing", "default" => ["A", "B"]}]
      assert Tags.expand_inserts(items, %{}) == ["A", "B"]
    end

    test "sub-list mode: appends named list to existing items" do
      items = [%{"text" => "Errands", "insert" => "errands", "items" => ["Other"]}]
      inserts = %{"errands" => ["Kaldi", "Costco"]}
      result = Tags.expand_inserts(items, inserts)
      assert [%{"text" => "Errands", "items" => ["Other", "Kaldi", "Costco"]}] = result
    end

    test "sub-list mode: keeps item text when list is missing" do
      items = [%{"text" => "Errands", "insert" => "missing"}]
      result = Tags.expand_inserts(items, %{})
      assert [%{"text" => "Errands"}] = result
    end

    test "important: true promotes strings to bold dicts" do
      items = [%{"insert" => "tasks", "important" => true}]
      inserts = %{"tasks" => ["Write", "Code"]}
      result = Tags.expand_inserts(items, inserts)
      assert [%{"text" => "Write", "important" => true}, %{"text" => "Code", "important" => true}] = result
    end

    test "recurses into nested items" do
      items = [%{"text" => "Parent", "items" => [%{"insert" => "sub"}]}]
      inserts = %{"sub" => ["Child"]}
      result = Tags.expand_inserts(items, inserts)
      assert [%{"text" => "Parent", "items" => ["Child"]}] = result
    end

    test "named list with display name auto-generates parent" do
      items = [%{"insert" => "tasks"}]
      inserts = %{"tasks" => %{"name" => "My Tasks", "items" => ["Write"]}}
      result = Tags.expand_inserts(items, inserts)
      assert [%{"text" => "My Tasks", "items" => ["Write"]}] = result
    end
  end

  # ── matches_tags? ───────────────────────────────────────────────────────────

  describe "matches_tags?/2" do
    test "plain string always matches" do
      assert Tags.matches_tags?("anything", ["mon"])
    end

    test "dict without only/except always matches" do
      assert Tags.matches_tags?(%{"text" => "hi"}, ["mon"])
    end

    test "only: matches when any tag present" do
      assert Tags.matches_tags?(%{"only" => ["mon", "tue"]}, ["mon", "weekday"])
      refute Tags.matches_tags?(%{"only" => ["sat"]}, ["mon", "weekday"])
    end

    test "only: handles string (not list)" do
      assert Tags.matches_tags?(%{"only" => "weekday"}, ["mon", "weekday"])
      refute Tags.matches_tags?(%{"only" => "weekend"}, ["mon", "weekday"])
    end

    test "except: matches when no tag present" do
      assert Tags.matches_tags?(%{"except" => ["easy-day"]}, ["mon", "weekday"])
      refute Tags.matches_tags?(%{"except" => ["easy-day"]}, ["mon", "easy-day"])
    end

    test "both only and except must pass" do
      item = %{"only" => ["weekday"], "except" => ["easy-day"]}
      assert Tags.matches_tags?(item, ["mon", "weekday"])
      refute Tags.matches_tags?(item, ["mon", "weekday", "easy-day"])
      refute Tags.matches_tags?(item, ["sat", "weekend"])
    end
  end

  # ── filter_items ────────────────────────────────────────────────────────────

  describe "filter_items/2" do
    test "removes non-matching items" do
      items = [
        "Plain",
        %{"text" => "Weekday only", "only" => ["weekday"]},
        %{"text" => "Weekend only", "only" => ["weekend"]}
      ]
      result = Tags.filter_items(items, ["mon", "weekday"])
      assert length(result) == 2
      assert "Plain" in result
      assert Enum.any?(result, &(is_map(&1) and &1["text"] == "Weekday only"))
    end

    test "recurses into nested items" do
      items = [
        %{
          "text" => "Parent",
          "items" => [
            %{"text" => "Child weekday", "only" => ["weekday"]},
            %{"text" => "Child weekend", "only" => ["weekend"]}
          ]
        }
      ]
      result = Tags.filter_items(items, ["mon", "weekday"])
      assert [%{"text" => "Parent", "items" => [%{"text" => "Child weekday"}]}] = result
    end
  end

  # ── filter_section ──────────────────────────────────────────────────────────

  describe "filter_section/2" do
    test "flow layout: filters items directly" do
      section = %{
        "layout" => "flow",
        "items" => [
          "Task A",
          %{"text" => "Weekday task", "only" => ["weekday"]},
          %{"text" => "Weekend task", "only" => ["weekend"]}
        ]
      }
      result = Tags.filter_section(section, ["mon", "weekday"])
      assert length(result["items"]) == 2
    end

    test "grid layout: filters top-level items" do
      section = %{
        "items" => [
          %{"type" => "checklist", "only" => ["weekday"], "title" => "W", "items" => []},
          %{"type" => "checklist", "only" => ["weekend"], "title" => "WE", "items" => []}
        ]
      }
      result = Tags.filter_section(section, ["mon", "weekday"])
      assert length(result["items"]) == 1
      assert hd(result["items"])["title"] == "W"
    end
  end
end
