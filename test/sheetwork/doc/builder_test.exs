defmodule Sheetwork.Doc.BuilderTest do
  use ExUnit.Case, async: true

  alias Sheetwork.Doc
  alias Sheetwork.Doc.Builder

  @basic_yaml_path Path.expand("../../fixtures/basic.yml", __DIR__)
  @weekly_yaml_path Path.expand("../../fixtures/weekly_instance.yml", __DIR__)

  # ── from_data: basic ────────────────────────────────────────────────────────

  describe "from_data/1 (basic)" do
    test "returns Doc with template basic" do
      data = %{"template" => "basic", "title" => "Test", "paper" => "a4", "sections" => []}
      doc = Builder.from_data(data)
      assert %Doc{template: "basic"} = doc
      assert doc.data["title"] == "Test"
    end
  end

  # ── from_data: weekly ───────────────────────────────────────────────────────

  describe "from_data/1 (weekly)" do
    setup do
      data = %{
        "template" => "weekly",
        "paper" => "a5",
        "blanklist_width" => "85%",
        "reflection_item_height" => "8em",
        "week_date_range" => %{"start" => "2026-02-09", "end" => "2026-02-15"},
        "quote" => %{"text" => "A quote.", "author" => "Someone"},
        "day_tags" => %{
          "mon" => %{"tags" => ["class"], "insertions" => [%{"insertion" => "errands", "items" => ["Kaldi"]}]},
          "tue" => ["gym-day"]
        },
        "core_habits" => [
          %{"text" => "Morning run", "except" => ["easy-day"]},
          "Meditation"
        ],
        "daily_checklist_section" => %{
          "layout" => "flow",
          "num_cols" => 3,
          "routines" => [
            %{
              "name" => "Daily",
              "items" => [
                "Wake up",
                %{"text" => "Gym", "only" => ["gym-day"]},
                %{"insert" => "errands", "important" => true}
              ]
            }
          ]
        },
        "reflection_items" => [
          "What happened today?",
          %{"text" => "Weekend only?", "only" => ["weekend"]}
        ]
      }

      %{data: data, doc: Builder.from_data(data)}
    end

    test "template is weekly", %{doc: doc} do
      assert doc.template == "weekly"
    end

    test "produces 7 days", %{doc: doc} do
      assert length(doc.data["days"]) == 7
    end

    test "week_header is set", %{doc: doc} do
      assert doc.data["week_header"] == "Week of February 9-15, 2026"
    end

    test "col_labels are long weekday names", %{doc: doc} do
      assert doc.data["col_labels"] == ~w[Monday Tuesday Wednesday Thursday Friday Saturday Sunday]
    end

    test "all_day_tags has 7 entries", %{doc: doc} do
      assert length(doc.data["all_day_tags"]) == 7
    end

    test "monday has class tag", %{doc: doc} do
      monday_tags = hd(doc.data["all_day_tags"])
      assert "class" in monday_tags
      assert "mon" in monday_tags
      assert "weekday" in monday_tags
    end

    test "date_long is formatted correctly", %{doc: doc} do
      monday = hd(doc.data["days"])
      assert monday["date_long"] == "Monday, February 9th, 2026"
    end

    test "date_short is formatted correctly", %{doc: doc} do
      monday = hd(doc.data["days"])
      assert monday["date_short"] == "Mon, Feb 9"
    end

    test "errands insert is expanded for monday", %{doc: doc} do
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]
      # Should have "Kaldi" inserted (as bold since important: true on marker)
      assert Enum.any?(items, fn
        %{"text" => "Kaldi", "important" => true} -> true
        _ -> false
      end)
    end

    test "gym item filtered out for monday (no gym-day tag)", %{doc: doc} do
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]
      refute Enum.any?(items, fn
        %{"text" => "Gym"} -> true
        _ -> false
      end)
    end

    test "weekend reflection item filtered out for monday", %{doc: doc} do
      monday = hd(doc.data["days"])
      refute "Weekend only?" in monday["reflection_items"]
    end

    test "weekend reflection item present for saturday", %{doc: doc} do
      saturday = Enum.at(doc.data["days"], 5)
      assert "Weekend only?" in saturday["reflection_items"]
    end

    test "day_items extracted for monday (regular task)", %{doc: doc} do
      monday = hd(doc.data["days"])
      assert [%{"text" => "Kaldi"}] = monday["day_items"]
    end

    test "tag_list extracted from day entry", %{doc: doc} do
      monday = hd(doc.data["days"])
      assert "class" in monday["tag_list"]
    end

    test "appointment item is bold with no time keys when times absent", %{data: data} do
      data = put_in(data, ["day_tags", "mon", "insertions"], [
        %{"insertion" => "errands", "items" => [%{"text" => "Doctor visit", "appointment" => true}, "Buy milk"]}
      ])
      doc = Builder.from_data(data)
      monday = hd(doc.data["days"])
      assert [
        %{"text" => "Doctor visit", "bold" => true},
        %{"text" => "Buy milk"}
      ] = monday["day_items"]
    end

    test "core_task item is bold, regular task is not", %{data: data} do
      data = put_in(data, ["day_tags", "mon", "insertions"], [
        %{"insertion" => "errands", "items" => [%{"text" => "Core thing", "core_task" => true}, "Other thing"]}
      ])
      doc = Builder.from_data(data)
      monday = hd(doc.data["days"])
      assert [
        %{"text" => "Core thing", "bold" => true},
        %{"text" => "Other thing"}
      ] = monday["day_items"]
    end

    test "appointment+core_task item is bold", %{data: data} do
      data = put_in(data, ["day_tags", "mon", "insertions"], [
        %{"insertion" => "errands", "items" => [%{"text" => "Class", "appointment" => true, "core_task" => true}]}
      ])
      doc = Builder.from_data(data)
      monday = hd(doc.data["days"])
      assert [%{"text" => "Class", "bold" => true}] = monday["day_items"]
    end

    test "appointment with times is still just bold text (times excluded)", %{data: data} do
      data = put_in(data, ["day_tags", "mon", "insertions"], [
        %{"insertion" => "errands", "items" => [%{"text" => "Class", "appointment" => true, "start_time" => "9:00", "end_time" => "11:00"}]}
      ])
      doc = Builder.from_data(data)
      monday = hd(doc.data["days"])
      assert [%{"text" => "Class", "bold" => true}] = monday["day_items"]
      refute Map.has_key?(hd(monday["day_items"]), "start_time")
    end

    test "order matches insertion order", %{data: data} do
      data = put_in(data, ["day_tags", "mon", "insertions"], [
        %{"insertion" => "errands", "items" => ["First", %{"text" => "Second", "core_task" => true}, "Third"]}
      ])
      doc = Builder.from_data(data)
      monday = hd(doc.data["days"])
      assert [
        %{"text" => "First"},
        %{"text" => "Second", "bold" => true},
        %{"text" => "Third"}
      ] = monday["day_items"]
    end

    test "day with no insertions omits day_items key", %{doc: doc} do
      tuesday = Enum.at(doc.data["days"], 1)
      refute Map.has_key?(tuesday, "day_items")
    end
  end

  # ── from_yaml_file ──────────────────────────────────────────────────────────

  describe "from_yaml_file/1" do
    test "loads basic YAML fixture" do
      doc = Builder.from_yaml_file(@basic_yaml_path)
      assert %Doc{template: "basic"} = doc
      assert doc.data["title"] == "Test Worksheet"
    end

    test "loads weekly instance with base merge" do
      doc = Builder.from_yaml_file(@weekly_yaml_path)
      assert %Doc{template: "weekly"} = doc
      # Base sets blanklist_width; instance has week_date_range
      assert doc.data["blanklist_width"] != nil
      assert doc.data["week_date_range"] != nil
    end
  end

  # ── Doc.to_json ─────────────────────────────────────────────────────────────

  describe "Doc.to_json/1" do
    test "produces valid JSON" do
      doc = Builder.from_data(%{"template" => "basic", "title" => "Hello", "paper" => "a4"})
      json = Doc.to_json(doc)
      decoded = Jason.decode!(json)
      assert decoded["title"] == "Hello"
    end

    test "converts Date structs to ISO strings" do
      data = %{
        "template" => "weekly",
        "paper" => "a5",
        "blanklist_width" => "85%",
        "reflection_item_height" => "8em",
        "week_date_range" => %{"start" => ~D[2026-02-09], "end" => ~D[2026-02-15]},
        "quote" => %{"text" => ".", "author" => "."},
        "day_tags" => %{},
        "core_habits" => [],
        "daily_checklist_section" => %{"layout" => "flow", "num_cols" => 3, "items" => []},
        "reflection_items" => []
      }
      doc = Builder.from_data(data)
      json = Doc.to_json(doc)
      decoded = Jason.decode!(json)
      # dates in the days array should be strings
      dates = decoded["dates"]
      assert is_list(dates)
      assert Enum.all?(dates, &is_binary/1)
    end
  end
end
