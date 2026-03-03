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
  end
end
