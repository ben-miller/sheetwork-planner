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
        "days" => %{
          "mon" => %{"tags" => ["class"]},
          "tue" => ["special"]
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
                %{"text" => "Gym", "only" => ["special"]},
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

    test "gym item filtered out for monday (no special tag)", %{doc: doc} do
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

    test "tag_list extracted from day entry", %{doc: doc} do
      monday = hd(doc.data["days"])
      assert "class" in monday["tag_list"]
    end


    # ── weekly_render contract ─────────────────────────────────────────────────
    # weekly_render in sheetwork-lib requires exactly these top-level keys.
    # If this test fails after a builder change, check that resolve_from_week
    # still outputs all required fields.

    test "doc.data contains all keys required by weekly_render", %{doc: doc} do
      required = ~w[
        template week_header col_labels all_day_tags dates days
        core_habits blanklist_width reflection_item_height
      ]

      for key <- required do
        assert Map.has_key?(doc.data, key), "doc.data missing required key: #{key}"
      end
    end

    test "each day has all fields required by weekly_render", %{doc: doc} do
      required_day_keys = ~w[date_long date_short tag_list checklist_section reflection_items]

      for day <- doc.data["days"] do
        for key <- required_day_keys do
          assert Map.has_key?(day, key), "day missing required key: #{key}"
        end

        assert is_list(day["checklist_section"]["items"]),
               "checklist_section.items must be a list"
      end
    end

    test "doc.data does not leak raw YAML-only keys to the top level", %{doc: doc} do
      # These keys exist in the raw YAML but are resolved into the days array.
      # If they appear here, from_data is incorrectly merging raw YAML into doc.data
      # (regression: the Map.merge approach that was tried and reverted).
      refute Map.has_key?(doc.data, "daily_checklist_section"),
             "daily_checklist_section should not be at top level — it is resolved per-day"

      refute Map.has_key?(doc.data, "reflection_items"),
             "reflection_items should not be at top level — they live inside each day"

      # "days" in output is the resolved array, not the raw per-day config map
      assert is_list(doc.data["days"]),
             "days should be a resolved list of day objects, not the raw YAML day config map"
    end

  end

  # ── hint_block routines ──────────────────────────────────────────────────────

  describe "hint_block routines" do
    defp base_weekly_data do
      %{
        "template" => "weekly",
        "paper" => "a5",
        "blanklist_width" => "85%",
        "reflection_item_height" => "8em",
        "week_date_range" => %{"start" => "2026-02-09", "end" => "2026-02-15"},
        "days" => %{},
        "core_habits" => [],
        "daily_checklist_section" => %{"layout" => "flow", "num_cols" => 3, "routines" => []},
        "reflection_items" => []
      }
    end

    test "hint_block with all hints tag-filtered → omitted from items" do
      data =
        put_in(base_weekly_data(), ["daily_checklist_section", "routines"], [
          %{
            "hint_block" => "Break",
            "only" => ["easy-day"],
            "hints" => ["Dance", "Do Nothing"]
          }
        ])

      doc = Builder.from_data(data)
      # Monday has no easy-day tag — the entire hint_block routine is filtered
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      refute Enum.any?(items, fn
        %{"hint_block" => _} -> true
        _ -> false
      end)
    end

    test "hint_block with matching hints → grouped dict in items" do
      data =
        put_in(base_weekly_data(), ["daily_checklist_section", "routines"], [
          %{
            "hint_block" => "Break",
            "hints" => ["Dance", "Do Nothing"]
          }
        ])

      doc = Builder.from_data(data)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.any?(items, fn
        %{"hint_block" => "Break", "hints" => ["Dance", "Do Nothing"]} -> true
        _ -> false
      end)
    end

    test "hint_block with separator → separator key present in output" do
      data =
        put_in(base_weekly_data(), ["daily_checklist_section", "routines"], [
          %{
            "hint_block" => "Relax",
            "hints" => ["Meditation"],
            "separator" => "Bedtime"
          }
        ])

      doc = Builder.from_data(data)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.any?(items, fn
        %{"hint_block" => "Relax", "hints" => ["Meditation"], "separator" => "Bedtime"} -> true
        _ -> false
      end)
    end

    test "hint_block with tag-filtered individual hints → only matching hints in output" do
      data =
        put_in(base_weekly_data(), ["daily_checklist_section", "routines"], [
          %{
            "hint_block" => "Relax",
            "hints" => [
              %{"text" => "Meditation", "except" => ["fri"]},
              %{"text" => "Movie", "only" => ["fri"]}
            ]
          }
        ])

      doc = Builder.from_data(data)
      # Monday (index 0) is not fri — Meditation shows, Movie doesn't
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.any?(items, fn
        %{"hint_block" => "Relax", "hints" => ["Meditation"]} -> true
        _ -> false
      end)
    end
  end

  describe "vacuous routine suppression" do
    defp base_weekly_data_2 do
      %{
        "template" => "weekly",
        "paper" => "a5",
        "blanklist_width" => "85%",
        "reflection_item_height" => "8em",
        "week_date_range" => %{"start" => "2026-02-09", "end" => "2026-02-15"},
        "core_habits" => [],
        "daily_checklist_section" => %{"layout" => "flow", "num_cols" => 3, "routines" => []},
        "days" => %{},
        "reflection_items" => []
      }
    end

    test "routine whose only items are separators and spacers is not rendered" do
      data =
        put_in(base_weekly_data_2(), ["daily_checklist_section", "routines"], [
          %{"routine" => "Afternoon Tasks", "items" => [%{"separator" => "Done"}, "___"]}
        ])

      doc = Builder.from_data(data)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      refute Enum.any?(items, &(&1 == "--- Afternoon Tasks ---")),
             "vacuous routine should not render its header"

      refute Enum.any?(items, fn
        %{"tail_separator" => _} -> true
        _ -> false
      end), "vacuous routine should not emit its tail separator into the flat list"
    end

    test "routine with at least one real item is rendered" do
      data =
        put_in(base_weekly_data_2(), ["daily_checklist_section", "routines"], [
          %{"routine" => "Morning", "items" => ["Wake up", "___"]}
        ])

      doc = Builder.from_data(data)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.any?(items, &(&1 == "--- Morning ---"))
    end
  end

  # ── tail_separator ───────────────────────────────────────────────────────────

  describe "tail separator" do
    defp base_weekly_data_3 do
      %{
        "template" => "weekly",
        "paper" => "a5",
        "blanklist_width" => "85%",
        "reflection_item_height" => "8em",
        "week_date_range" => %{"start" => "2026-02-09", "end" => "2026-02-15"},
        "core_habits" => [],
        "daily_checklist_section" => %{"layout" => "flow", "num_cols" => 3, "routines" => []},
        "days" => %{},
        "reflection_items" => []
      }
    end

    test "named separator produces tail_separator dict, not labeled string" do
      data =
        put_in(base_weekly_data_3(), ["daily_checklist_section", "routines"], [
          %{"routine" => "Afternoon Tasks", "items" => ["Do laundry", %{"separator" => "Done"}]}
        ])

      doc = Builder.from_data(data)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.any?(items, fn
        %{"tail_separator" => "Done"} -> true
        _ -> false
      end), "named separator should produce tail_separator dict"

      refute Enum.any?(items, fn
        "--- Done ---" -> true
        _ -> false
      end), "named separator should not produce a labeled string"
    end

    test "routine with real item + named separator renders header" do
      data =
        put_in(base_weekly_data_3(), ["daily_checklist_section", "routines"], [
          %{"routine" => "Afternoon Tasks", "items" => ["Do laundry", %{"separator" => "Done"}]}
        ])

      doc = Builder.from_data(data)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.any?(items, &(&1 == "--- Afternoon Tasks ---")),
             "routine with a real item should render its header"
    end

    test "unnamed separator whose items are all filtered is dropped" do
      # When all items between a "---" and the next separator/end are filtered out,
      # the "---" should be stripped to avoid two separators appearing adjacent.
      data =
        put_in(base_weekly_data_3(), ["daily_checklist_section", "routines"], [
          %{
            "routine" => "Tasks",
            "items" => [
              "Wake up",
              "---",
              %{"text" => "Gym", "only" => ["gym"]},  # filtered on Monday (no gym tag)
              %{"separator" => "Done"},
              "___"
            ]
          }
        ])

      doc = Builder.from_data(data)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      # "---" should be stripped because it had no real items before Done
      refute Enum.member?(items, "---"),
             "lonely --- before tail_separator should be stripped"

      # But the tail_separator should still be present
      assert Enum.any?(items, fn
               %{"tail_separator" => "Done"} -> true
               _ -> false
             end)
    end

    test "routine whose only non-spacer item is a named separator is vacuous" do
      data =
        put_in(base_weekly_data_3(), ["daily_checklist_section", "routines"], [
          %{"routine" => "Afternoon Tasks", "items" => [%{"separator" => "Done"}, "___"]}
        ])

      doc = Builder.from_data(data)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      refute Enum.any?(items, &(&1 == "--- Afternoon Tasks ---")),
             "routine with only tail_separator and spacer should not render its header"
    end
  end

  # ── standalone separator (section delimiter) ─────────────────────────────────

  describe "standalone separator delimiter" do
    defp base_weekly_data_4 do
      %{
        "template" => "weekly",
        "paper" => "a5",
        "blanklist_width" => "85%",
        "reflection_item_height" => "8em",
        "week_date_range" => %{"start" => "2026-02-09", "end" => "2026-02-15"},
        "core_habits" => [],
        "daily_checklist_section" => %{"layout" => "flow", "num_cols" => 3, "routines" => []},
        "days" => %{},
        "reflection_items" => []
      }
    end

    test "standalone separator renders tail_separator even with no real items" do
      data =
        put_in(base_weekly_data_4(), ["daily_checklist_section", "routines"], [
          %{"separator" => "Done"}
        ])

      doc = Builder.from_data(data)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.any?(items, fn
        %{"tail_separator" => "Done"} -> true
        _ -> false
      end)
    end

    test "standalone separator with except tag is filtered on matching day" do
      data =
        put_in(base_weekly_data_4(), ["daily_checklist_section", "routines"], [
          %{"separator" => "Done", "except" => ["mon"]}
        ])

      doc = Builder.from_data(data)
      # Monday (first day) has the "mon" tag — delimiter should be excluded
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      refute Enum.any?(items, fn
        %{"tail_separator" => "Done"} -> true
        _ -> false
      end)
    end

    test "standalone separator with except tag renders on non-matching day" do
      data =
        put_in(base_weekly_data_4(), ["daily_checklist_section", "routines"], [
          %{"separator" => "Done", "except" => ["mon"]}
        ])

      doc = Builder.from_data(data)
      # Tuesday (second day) does not have "mon" tag — delimiter should appear
      tuesday = Enum.at(doc.data["days"], 1)
      items = tuesday["checklist_section"]["items"]

      assert Enum.any?(items, fn
        %{"tail_separator" => "Done"} -> true
        _ -> false
      end)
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
        "days" => %{},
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
