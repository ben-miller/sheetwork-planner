defmodule Sheetwork.ImporterTest do
  use ExUnit.Case, async: true

  alias Sheetwork.Importer
  alias Sheetwork.Schema.Task

  @base_data %{
    "template" => "weekly",
    "paper" => "a5",
    "blanklist_width" => "85%",
    "reflection_item_height" => "8em",
    "week_date_range" => %{"start" => "2026-02-09", "end" => "2026-02-15"},
    "core_habits" => [],
    "daily_checklist_section" => %{
      "layout" => "flow",
      "num_cols" => 3,
      "routines" => []
    },
    "reflection_items" => []
  }


  describe "parse_weekly_map/1 — routine tasks" do
    test "routine items become Task structs with kind :item" do
      data = put_in(@base_data, ["daily_checklist_section", "routines"], [
        %{"name" => "Morning", "items" => ["Wake up", "Brush teeth"]}
      ])
      {:ok, week} = Importer.parse_weekly_map(data)
      monday = hd(week.days)
      routine = monday.schedule.routines |> Enum.find(&(&1.name == "Morning"))
      assert [%Task{kind: :item, text: "Wake up"}, %Task{kind: :item, text: "Brush teeth"}] = routine.tasks
    end

    test "hint_block hints become Task structs with kind :hint" do
      data = put_in(@base_data, ["daily_checklist_section", "routines"], [
        %{"hint_block" => "Break", "hints" => ["Dance", "Rest"]}
      ])
      {:ok, week} = Importer.parse_weekly_map(data)
      monday = hd(week.days)
      routine = monday.schedule.routines |> Enum.find(&(&1.name == "Break"))
      assert [%Task{kind: :hint, text: "Dance"}, %Task{kind: :hint, text: "Rest"}] = routine.tasks
    end

    test "insert marker becomes Task with kind :slot" do
      data = put_in(@base_data, ["daily_checklist_section", "routines"], [
        %{"name" => "Daily", "items" => [%{"insert" => "errands"}]}
      ])
      {:ok, week} = Importer.parse_weekly_map(data)
      monday = hd(week.days)
      routine = monday.schedule.routines |> Enum.find(&(&1.name == "Daily"))
      assert [%Task{kind: :slot, slot_name: "errands"}] = routine.tasks
    end

    test "order_key is set correctly" do
      data = put_in(@base_data, ["daily_checklist_section", "routines"], [
        %{"name" => "Morning", "items" => ["A", "B", "C"]}
      ])
      {:ok, week} = Importer.parse_weekly_map(data)
      monday = hd(week.days)
      routine = monday.schedule.routines |> Enum.find(&(&1.name == "Morning"))
      keys = Enum.map(routine.tasks, & &1.order_key)
      assert keys == Enum.sort(keys), "order_keys should be lexicographically sorted"
    end
  end

  describe "order_key/1" do
    test "position 1 produces zero-padded string" do
      assert Importer.order_key(1) == "000001"
    end

    test "position 26 is zero-padded" do
      assert Importer.order_key(26) == "000026"
    end

    test "position 100 is zero-padded" do
      assert Importer.order_key(100) == "000100"
    end

    test "keys are lexicographically ordered across any range" do
      keys = Enum.map(1..100, &Importer.order_key/1)
      assert keys == Enum.sort(keys)
    end
  end
end
