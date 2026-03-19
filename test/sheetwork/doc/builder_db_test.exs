defmodule Sheetwork.Doc.BuilderDbTest do
  # Tests the DB-load path: Builder.from_week(integer).
  # Requires DB because it exercises Repo.preload([container: :tasks]).
  use Sheetwork.DataCase, async: false

  alias Sheetwork.Doc.Builder
  alias Sheetwork.Importer
  alias Sheetwork.Repo
  alias Sheetwork.Schema.{Container, Task, RoutineTemplate}

  # Insert tasks directly into an insertion container (simulating channel mutations).
  defp seed_insertion_tasks(saved, day_of_week, insertion_name, tasks) do
    week = Repo.preload(saved, days: [insertions: :container])
    day = Enum.find(week.days, &(&1.day_of_week == day_of_week))
    ins = Enum.find(day.insertions, &(&1.name == insertion_name))
    Enum.each(Enum.with_index(tasks, 1), fn {attrs, pos} ->
      Repo.insert!(struct(Task, Map.merge(%{container_id: ins.container_id, kind: :item, order_key: Importer.order_key(pos)}, attrs)))
    end)
  end

  defp seed_week_slot_tasks(saved, slot_type, tasks) do
    week = Repo.preload(saved, week_slots: :container)
    slot = Enum.find(week.week_slots, &(&1.slot_type == slot_type))
    Enum.each(Enum.with_index(tasks, 1), fn {attrs, pos} ->
      Repo.insert!(struct(Task, Map.merge(%{container_id: slot.container_id, kind: :item, order_key: Importer.order_key(pos)}, attrs)))
    end)
  end

  # Seed a routine template so Builder.from_week uses it for days without DB routines.
  defp seed_template(routines) do
    {:ok, container} = Repo.insert(%Container{kind: "routine_template", name: "routine_template"})
    Repo.delete_all(RoutineTemplate)
    {:ok, _} = Repo.insert(%RoutineTemplate{container_id: container.id})

    Enum.with_index(routines, 0)
    |> Enum.each(fn {{kind, name, children, opts}, pos} ->
      {:ok, routine_task} = Repo.insert(%Task{
        kind: kind,
        text: name,
        container_id: container.id,
        order_key: String.pad_leading(Integer.to_string(pos), 4, "0"),
        only_tags: Keyword.get(opts, :only_tags, []),
        except_tags: Keyword.get(opts, :except_tags, []),
        separator: Keyword.get(opts, :separator)
      })

      Enum.with_index(children, 0)
      |> Enum.each(fn {{child_kind, child_attrs}, cpos} ->
        Repo.insert!(struct(Task, Map.merge(
          %{kind: child_kind, container_id: container.id, parent_id: routine_task.id,
            order_key: String.pad_leading(Integer.to_string(cpos), 4, "0"),
            only_tags: [], except_tags: []},
          child_attrs
        )))
      end)
    end)
  end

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
      "routines" => []
    },
    "days" => %{},
    "reflection_items" => ["What went well?"]
  }

  describe "from_week/1 with DB-loaded week (container.tasks path)" do
    setup do
      seed_template([
        {:routine, "Morning", [
          {:item, %{text: "Wake up"}},
          {:slot, %{slot_name: "errands", important: true}}
        ], []},
        {:hint_block, "Ideas", [
          {:hint, %{text: "Read"}},
          {:hint, %{text: "Walk"}}
        ], []}
      ])
      :ok
    end

    test "routine tasks are resolved correctly from DB" do
      {:ok, saved} = Importer.import_weekly_map(@base_data)

      doc = Builder.from_week(saved.id)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.any?(items, fn item -> item == "--- Morning ---" end),
             "routine name separator missing from checklist"

      assert Enum.any?(items, fn item -> item == "Wake up" end),
             "routine item 'Wake up' missing from checklist"
    end

    test "insertion items are expanded correctly from DB" do
      {:ok, saved} = Importer.import_weekly_map(@base_data)
      seed_insertion_tasks(saved, 1, "errands", [
        %{text: "Post office"},
        %{text: "Dentist", appointment: false}
      ])

      doc = Builder.from_week(saved.id)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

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
      seed_insertion_tasks(saved, 1, "errands", [%{text: "Dentist", appointment: true}])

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
      seed_week_slot_tasks(saved, "movies", [%{text: "Stalker"}, %{text: "Rashomon"}])

      doc = Builder.from_week(saved.id)

      week_slots = doc.data["week_slots"] || []

      movies_slot = Enum.find(week_slots, &(&1["slot_type"] == "movies"))
      assert movies_slot != nil, "movies week_slot missing from doc"

      item_texts = Enum.map(movies_slot["items"], & &1["text"])
      assert "Stalker" in item_texts
      assert "Rashomon" in item_texts
    end

    test "in-memory and DB paths produce identical routine items for monday" do
      in_memory_data = put_in(@base_data, ["daily_checklist_section", "routines"], [
        %{"name" => "Morning", "items" => ["Wake up", %{"insert" => "errands", "important" => true}]},
        %{"hint_block" => "Ideas", "hints" => ["Read", "Walk"]}
      ])

      {:ok, in_memory_week} = Importer.parse_weekly_map(in_memory_data)
      {:ok, saved} = Importer.import_weekly_map(@base_data)

      doc_memory = Builder.from_week(in_memory_week)
      doc_db = Builder.from_week(saved.id)

      monday_memory = hd(doc_memory.data["days"])
      monday_db = hd(doc_db.data["days"])

      routine_items = fn items ->
        Enum.filter(items, fn
          str when is_binary(str) -> true
          %{"hint_block" => _} -> true
          _ -> false
        end)
      end

      assert routine_items.(monday_memory["checklist_section"]["items"]) ==
             routine_items.(monday_db["checklist_section"]["items"])
    end
  end
end
