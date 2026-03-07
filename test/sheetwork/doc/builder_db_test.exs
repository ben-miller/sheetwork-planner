defmodule Sheetwork.Doc.BuilderDbTest do
  # Tests the DB-load path: Builder.from_week(integer).
  # Requires DB because it exercises Repo.preload([container: :tasks]).
  use Sheetwork.DataCase, async: false

  alias Sheetwork.Doc.Builder
  alias Sheetwork.Importer

  @base_data %{
    "template" => "weekly",
    "paper" => "a5",
    "blanklist_width" => "85%",
    "reflection_item_height" => "8em",
    "week_date_range" => %{"start" => "2026-01-05", "end" => "2026-01-11"},
    "core_habits" => [],
    "daily_checklist_section" => %{
      "layout" => "flow",
      "num_cols" => 3,
      "routines" => [
        %{
          "name" => "Morning",
          "items" => [
            "Wake up",
            %{"insert" => "errands", "important" => true}
          ]
        },
        %{
          "hint_block" => "Ideas",
          "hints" => ["Read", "Walk"]
        }
      ]
    },
    "days" => %{
      "mon" => %{
        "insertions" => [
          %{"insertion" => "errands", "items" => ["Post office", %{"text" => "Dentist", "appointment" => true}]}
        ]
      }
    },
    "reflection_items" => ["What went well?"]
  }

  # Regression: DB-loaded structs have virtual `tasks: []` on routines/insertions/week_slots.
  # The task data lives in `container.tasks`. If the accessor functions don't check
  # `tasks != []` before falling through to `container.tasks`, they return empty lists.
  describe "from_week/1 with DB-loaded week (container.tasks path)" do
    test "routine tasks are resolved correctly from DB" do
      {:ok, saved} = Importer.import_weekly_map(@base_data)

      doc = Builder.from_week(saved.id)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      # Morning routine header + Wake up item should appear
      assert Enum.any?(items, fn item -> item == "--- Morning ---" end),
             "routine name separator missing from checklist"

      assert Enum.any?(items, fn item -> item == "Wake up" end),
             "routine item 'Wake up' missing from checklist"
    end

    test "insertion items are expanded correctly from DB" do
      {:ok, saved} = Importer.import_weekly_map(@base_data)

      doc = Builder.from_week(saved.id)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      # The slot task has important: true, so all expanded items become %{"text" => ..., "important" => true}
      assert Enum.any?(items, fn
        %{"text" => "Post office", "important" => true} -> true
        _ -> false
      end), "insertion item 'Post office' (with important: true from slot) missing. items=#{inspect(items)}"

      assert Enum.any?(items, fn
        %{"text" => "Dentist", "important" => true} -> true
        _ -> false
      end), "insertion item 'Dentist' missing. items=#{inspect(items)}"
    end

    test "appointment insertion items appear in day_items agenda" do
      {:ok, saved} = Importer.import_weekly_map(@base_data)

      doc = Builder.from_week(saved.id)
      monday = hd(doc.data["days"])

      assert Enum.any?(monday["day_items"] || [], fn
        %{"text" => "Dentist", "bold" => true} -> true
        _ -> false
      end), "appointment item should be bold in day_items"
    end

    test "hint_block hints appear in checklist" do
      {:ok, saved} = Importer.import_weekly_map(@base_data)

      doc = Builder.from_week(saved.id)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.any?(items, fn
        %{"hint_block" => "Ideas", "hints" => hints} -> "Read" in hints and "Walk" in hints
        _ -> false
      end), "hint_block 'Ideas' missing from checklist"
    end

    test "week_slots resolved correctly from DB" do
      data =
        Map.merge(@base_data, %{
          "slot_targets" => %{
            "movies" => %{"scope" => "week", "label" => "Movies"}
          },
          "movies" => ["Stalker", "Rashomon"]
        })

      {:ok, saved} = Importer.import_weekly_map(data)

      doc = Builder.from_week(saved.id)

      week_slots = doc.data["week_slots"] || []

      movies_slot = Enum.find(week_slots, &(&1["slot_type"] == "movies"))
      assert movies_slot != nil, "movies week_slot missing from doc"

      item_texts = Enum.map(movies_slot["items"], & &1["text"])
      assert "Stalker" in item_texts
      assert "Rashomon" in item_texts
    end

    test "in-memory and DB paths produce identical checklist items for monday" do
      {:ok, in_memory_week} = Importer.parse_weekly_map(@base_data)
      {:ok, saved} = Importer.import_weekly_map(@base_data)

      doc_memory = Builder.from_week(in_memory_week)
      doc_db = Builder.from_week(saved.id)

      monday_memory = hd(doc_memory.data["days"])
      monday_db = hd(doc_db.data["days"])

      assert monday_memory["checklist_section"]["items"] == monday_db["checklist_section"]["items"]
    end
  end
end
