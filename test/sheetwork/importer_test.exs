defmodule Sheetwork.ImporterTest do
  use ExUnit.Case, async: true

  alias Sheetwork.Importer
  alias Sheetwork.Schema.ChecklistItem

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

  describe "parse_weekly_map/1 — insertion item flags" do
    test "plain string item has false for all flags" do
      data = put_in(@base_data, ["day_tags"], %{
        "mon" => %{"insertions" => [%{"insertion" => "tasks", "items" => ["Buy milk"]}]}
      })
      {:ok, week} = Importer.parse_weekly_map(data)
      monday = Enum.find(week.days, &(&1.day_of_week == 1))
      item = monday.insertions |> hd() |> Map.fetch!(:insertion_items) |> hd()
      assert %ChecklistItem{text: "Buy milk", appointment: false, core_task: false} = item
    end

    test "appointment flag is parsed from dict item" do
      data = put_in(@base_data, ["day_tags"], %{
        "mon" => %{"insertions" => [%{"insertion" => "tasks", "items" => [%{"text" => "Doctor", "appointment" => true}]}]}
      })
      {:ok, week} = Importer.parse_weekly_map(data)
      monday = Enum.find(week.days, &(&1.day_of_week == 1))
      item = monday.insertions |> hd() |> Map.fetch!(:insertion_items) |> hd()
      assert %ChecklistItem{text: "Doctor", appointment: true, core_task: false} = item
    end

    test "core_task flag is parsed from dict item" do
      data = put_in(@base_data, ["day_tags"], %{
        "mon" => %{"insertions" => [%{"insertion" => "tasks", "items" => [%{"text" => "Main thing", "core_task" => true}]}]}
      })
      {:ok, week} = Importer.parse_weekly_map(data)
      monday = Enum.find(week.days, &(&1.day_of_week == 1))
      item = monday.insertions |> hd() |> Map.fetch!(:insertion_items) |> hd()
      assert %ChecklistItem{text: "Main thing", appointment: false, core_task: true} = item
    end

    test "both flags parsed when both set" do
      data = put_in(@base_data, ["day_tags"], %{
        "mon" => %{"insertions" => [%{"insertion" => "tasks", "items" => [%{"text" => "Class", "appointment" => true, "core_task" => true}]}]}
      })
      {:ok, week} = Importer.parse_weekly_map(data)
      monday = Enum.find(week.days, &(&1.day_of_week == 1))
      item = monday.insertions |> hd() |> Map.fetch!(:insertion_items) |> hd()
      assert %ChecklistItem{text: "Class", appointment: true, core_task: true} = item
    end
  end
end
