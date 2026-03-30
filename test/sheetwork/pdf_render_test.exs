defmodule Sheetwork.PdfRenderTest do
  # async: false — NIF font loader is global state; parallel renders are fine
  # but we don't want to race on first-load timing in tests.
  use ExUnit.Case, async: false

  alias Sheetwork.Doc
  alias Sheetwork.Doc.Builder
  alias Sheetwork.Pdf

  @weekly_yaml_path Path.expand("../fixtures/weekly_instance.yml", __DIR__)

  describe "Pdf.render/1" do
    test "renders weekly fixture successfully" do
      doc = Builder.from_yaml_file(@weekly_yaml_path)
      result = Pdf.render(doc)
      assert is_binary(result), "render failed: #{inspect(result)}"
      assert byte_size(result) > 10_000, "PDF suspiciously small (#{byte_size(result)} bytes)"
    end

    test "returns :compile_error for a doc missing required fields" do
      # weekly_render requires blanklist_width, reflection_item_height, days, etc.
      # A near-empty doc should trigger a Typst compile error.
      doc = %Doc{template: "weekly", data: %{"template" => "weekly"}}
      result = Pdf.render(doc)
      assert result == :compile_error
    end

    test "renders weekly doc with hint_block in routines" do
      data = %{
        "template" => "weekly",
        "paper" => "a5",
        "blanklist_width" => "85%",
        "reflection_item_height" => "8em",
        "week_date_range" => %{"start" => "2026-02-09", "end" => "2026-02-15"},
        "quote" => %{"text" => "Quote.", "author" => "Author"},
        "day_tags" => %{},
        "core_habits" => [],
        "daily_checklist_section" => %{
          "layout" => "flow",
          "num_cols" => 3,
          "routines" => [
            %{
              "routine" => "Evening",
              "items" => ["Dinner", "Dishes"]
            },
            %{
              "hint_block" => "Break",
              "hints" => ["Dance", "Do Nothing"]
            },
            %{
              "hint_block" => "Relax",
              "hints" => ["Movie", "Proust"],
              "separator" => "Bedtime"
            }
          ]
        },
        "reflection_items" => []
      }

      doc = Builder.from_data(data)
      result = Pdf.render(doc)
      assert is_binary(result), "render failed: #{inspect(result)}"
      assert byte_size(result) > 10_000, "PDF suspiciously small (#{byte_size(result)} bytes)"
    end

    test "renders weekly doc with only_insert sub_checklist" do
      data = %{
        "template" => "weekly",
        "paper" => "a5",
        "blanklist_width" => "85%",
        "reflection_item_height" => "8em",
        "week_date_range" => %{"start" => "2026-02-09", "end" => "2026-02-15"},
        "quote" => %{"text" => "Quote.", "author" => "Author"},
        "day_tags" => %{
          "mon" => %{
            "tags" => ["class"],
            "insertions" => [%{"insertion" => "at_combini", "items" => ["Pocari Sweat"]}]
          }
        },
        "core_habits" => [],
        "daily_checklist_section" => %{
          "layout" => "flow",
          "num_cols" => 3,
          "routines" => [
            %{
              "name" => "Daily",
              "items" => [
                "Wake up",
                %{
                  "text" => "711",
                  "only_insert" => "at_combini",
                  "items" => [%{"insert" => "at_combini", "important" => true}]
                }
              ]
            }
          ]
        },
        "reflection_items" => []
      }

      doc = Builder.from_data(data)
      result = Pdf.render(doc)
      assert is_binary(result), "render failed: #{inspect(result)}"
      assert byte_size(result) > 10_000, "PDF suspiciously small (#{byte_size(result)} bytes)"
    end

    test "layout-crammed tag sets layout to layout-crammed in checklist_section and renders" do
      data = %{
        "template" => "weekly",
        "paper" => "a5",
        "blanklist_width" => "85%",
        "reflection_item_height" => "8em",
        "week_date_range" => %{"start" => "2026-02-09", "end" => "2026-02-15"},
        "quote" => %{"text" => "Quote.", "author" => "Author"},
        "days" => %{
          "mon" => %{"tags" => ["layout-crammed"]}
        },
        "core_habits" => [],
        "daily_checklist_section" => %{
          "layout" => "flow",
          "num_cols" => 3,
          "routines" => [
            %{"routine" => "Morning", "items" => ["Wake up", "Breakfast"]},
            %{"routine" => "Evening", "items" => ["Dinner", "Dishes"]}
          ]
        },
        "reflection_items" => []
      }

      doc = Builder.from_data(data)

      monday = hd(doc.data["days"])
      assert monday["checklist_section"]["layout"] == "layout-crammed",
             "layout-crammed tag should set layout to layout-crammed on monday's checklist_section"

      # Days without the tag must use plain flow
      tuesday = Enum.at(doc.data["days"], 1)
      assert tuesday["checklist_section"]["layout"] == "flow",
             "day without layout-crammed tag should have layout: flow"

      result = Pdf.render(doc)
      assert is_binary(result), "render failed: #{inspect(result)}"
      assert byte_size(result) > 10_000, "PDF suspiciously small (#{byte_size(result)} bytes)"
    end

    test "exclude-agenda tag suppresses day_items and renders" do
      data = %{
        "template" => "weekly",
        "paper" => "a5",
        "blanklist_width" => "85%",
        "reflection_item_height" => "8em",
        "week_date_range" => %{"start" => "2026-02-09", "end" => "2026-02-15"},
        "quote" => %{"text" => "Quote.", "author" => "Author"},
        "days" => %{
          "mon" => %{"tags" => ["exclude-agenda"]}
        },
        "core_habits" => [],
        "daily_checklist_section" => %{
          "layout" => "flow",
          "num_cols" => 3,
          "routines" => [
            %{
              "routine" => "Morning",
              "items" => [%{"text" => "Gym", "highlight" => true}]
            }
          ]
        },
        "reflection_items" => []
      }

      doc = Builder.from_data(data)

      monday = hd(doc.data["days"])
      refute Map.has_key?(monday, "day_items"),
             "exclude-agenda tag should suppress day_items on monday"

      result = Pdf.render(doc)
      assert is_binary(result), "render failed: #{inspect(result)}"
      assert byte_size(result) > 10_000, "PDF suspiciously small (#{byte_size(result)} bytes)"
    end

    test "named separator produces tail_separator map (not string) and renders" do
      data = %{
        "template" => "weekly",
        "paper" => "a5",
        "blanklist_width" => "85%",
        "reflection_item_height" => "8em",
        "week_date_range" => %{"start" => "2026-02-09", "end" => "2026-02-15"},
        "quote" => %{"text" => "Quote.", "author" => "Author"},
        "day_tags" => %{},
        "core_habits" => [],
        "daily_checklist_section" => %{
          "layout" => "flow",
          "num_cols" => 3,
          "routines" => [
            %{
              "routine" => "Afternoon",
              "items" => ["Do laundry", %{"separator" => "Done"}]
            }
          ]
        },
        "reflection_items" => []
      }

      doc = Builder.from_data(data)

      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.any?(items, fn
               %{"tail_separator" => "Done"} -> true
               _ -> false
             end), "named separator should produce a tail_separator map, got: #{inspect(items)}"

      refute Enum.any?(items, &(&1 == "--- Done ---")),
             "named separator must not produce the old labeled-string format"

      result = Pdf.render(doc)
      assert is_binary(result), "render failed: #{inspect(result)}"
      assert byte_size(result) > 10_000, "PDF suspiciously small (#{byte_size(result)} bytes)"
    end

    test "spacer item produces '___' in items list and renders" do
      data = %{
        "template" => "weekly",
        "paper" => "a5",
        "blanklist_width" => "85%",
        "reflection_item_height" => "8em",
        "week_date_range" => %{"start" => "2026-02-09", "end" => "2026-02-15"},
        "quote" => %{"text" => "Quote.", "author" => "Author"},
        "day_tags" => %{},
        "core_habits" => [],
        "daily_checklist_section" => %{
          "layout" => "flow",
          "num_cols" => 3,
          "routines" => [
            %{
              "routine" => "Morning",
              "items" => ["Wake up", "___", "Breakfast"]
            }
          ]
        },
        "reflection_items" => []
      }

      doc = Builder.from_data(data)

      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.member?(items, "___"),
             "spacer '___' should appear in the items list, got: #{inspect(items)}"

      result = Pdf.render(doc)
      assert is_binary(result), "render failed: #{inspect(result)}"
      assert byte_size(result) > 10_000, "PDF suspiciously small (#{byte_size(result)} bytes)"
    end

    test "layout-pinned tag activates pinned layout; new_column routines set column breaks" do
      data = %{
        "template" => "weekly",
        "paper" => "a5",
        "blanklist_width" => "85%",
        "reflection_item_height" => "8em",
        "week_date_range" => %{"start" => "2026-02-09", "end" => "2026-02-15"},
        "quote" => %{"text" => "Quote.", "author" => "Author"},
        "days" => %{
          "mon" => %{"tags" => ["layout-pinned"]}
        },
        "core_habits" => [],
        "daily_checklist_section" => %{
          "layout" => "flow",
          "num_cols" => 3,
          "routines" => [
            %{"name" => "Morning", "items" => ["Wake up", "Breakfast"]},
            %{"name" => "Afternoon", "new_column" => true, "items" => ["Lunch", "Nap"]},
            %{"name" => "Evening", "new_column" => true, "items" => ["Dinner", "Sleep"]}
          ]
        },
        "reflection_items" => []
      }

      doc = Builder.from_data(data)
      monday = hd(doc.data["days"])
      assert monday["checklist_section"]["layout"] == "layout-pinned",
             "layout-pinned tag should activate pinned layout"

      tuesday = Enum.at(doc.data["days"], 1)
      assert tuesday["checklist_section"]["layout"] == "flow",
             "days without layout-pinned tag should use flow"

      result = Pdf.render(doc)
      assert is_binary(result), "render failed: #{inspect(result)}"
      assert byte_size(result) > 10_000, "PDF suspiciously small (#{byte_size(result)} bytes)"
    end

    test "standalone separator delimiter always renders its tail_separator and renders PDF" do
      data = %{
        "template" => "weekly",
        "paper" => "a5",
        "blanklist_width" => "85%",
        "reflection_item_height" => "8em",
        "week_date_range" => %{"start" => "2026-02-09", "end" => "2026-02-15"},
        "quote" => %{"text" => "Quote.", "author" => "Author"},
        "day_tags" => %{},
        "core_habits" => [],
        "daily_checklist_section" => %{
          "layout" => "flow",
          "num_cols" => 3,
          "routines" => [
            %{"routine" => "Morning", "items" => ["Wake up"]},
            %{"separator" => "Bedtime"}
          ]
        },
        "reflection_items" => []
      }

      doc = Builder.from_data(data)

      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.any?(items, fn
               %{"tail_separator" => "Bedtime"} -> true
               _ -> false
             end), "standalone separator should always emit tail_separator, got: #{inspect(items)}"

      result = Pdf.render(doc)
      assert is_binary(result), "render failed: #{inspect(result)}"
      assert byte_size(result) > 10_000, "PDF suspiciously small (#{byte_size(result)} bytes)"
    end
  end
end
