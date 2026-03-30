defmodule Sheetwork.Doc.BuilderDbTest do
  # Tests the DB-load path: Builder.from_week(integer).
  # Requires DB because it exercises Repo.preload([container: :tasks]).
  use Sheetwork.DataCase, async: false

  alias Sheetwork.Doc.Builder
  alias Sheetwork.Importer
  alias Sheetwork.Repo
  import Ecto.Query

  alias Sheetwork.Schema.{Container, Task, RoutineTemplate, SlotTrack, Tag}

  defp add_day_tag(saved, day_of_week, tag_name) do
    week = Repo.preload(saved, :days)
    day = Enum.find(week.days, &(&1.day_of_week == day_of_week))
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    Repo.insert_all(Tag, [%{name: tag_name, label: tag_name, inserted_at: now, updated_at: now}], on_conflict: :nothing)
    tag = Repo.get_by!(Tag, name: tag_name)
    Repo.insert_all("day_tags", [%{day_id: day.id, tag_id: tag.id}], on_conflict: :nothing)
  end

  # Insert tasks directly into an insertion container (simulating channel mutations).
  defp seed_insertion_tasks(saved, day_of_week, insertion_name, tasks) do
    week = Repo.preload(saved, days: [insertion_containers: :slot_track])
    day = Enum.find(week.days, &(&1.day_of_week == day_of_week))
    ins = Enum.find(day.insertion_containers, &(&1.slot_track.name == insertion_name))
    Enum.each(Enum.with_index(tasks, 1), fn {attrs, pos} ->
      Repo.insert!(struct(Task, Map.merge(%{container_id: ins.id, kind: :item, order_key: Importer.order_key(pos)}, attrs)))
    end)
  end

  defp seed_week_slot_tasks(saved, slot_name, tasks) do
    # Ensure slot_track + week_slot_container exist for this slot name.
    slot_track =
      case Repo.get_by(SlotTrack, name: slot_name) do
        nil ->
          {:ok, st} = Repo.insert(%SlotTrack{name: slot_name, scope: "week"})
          st
        st -> st
      end

    container =
      case Repo.one(from c in Container,
             where: c.slot_track_id == ^slot_track.id and c.week_id == ^saved.id and c.kind == "week_slot") do
        nil ->
          {:ok, c} = Repo.insert(%Container{kind: "week_slot", slot_track_id: slot_track.id, week_id: saved.id})
          c
        c -> c
      end

    Enum.each(Enum.with_index(tasks, 1), fn {attrs, pos} ->
      Repo.insert!(struct(Task, Map.merge(%{container_id: container.id, kind: :item, order_key: Importer.order_key(pos)}, attrs)))
    end)
  end

  # Resolve slot_name to slot_track_id for task insertion (slot_name is virtual).
  defp resolve_slot_name(attrs) do
    case Map.pop(attrs, :slot_name) do
      {nil, attrs} -> attrs
      {slot_name, attrs} ->
        slot_track = case Repo.get_by(SlotTrack, name: slot_name) do
          nil -> elem(Repo.insert(%SlotTrack{name: slot_name, scope: "day"}), 1)
          st -> st
        end
        Map.put(attrs, :slot_track_id, slot_track.id)
    end
  end

  # Seed a routine template so Builder.from_week uses it for days without DB routines.
  defp seed_template(routines) do
    {:ok, container} = Repo.insert(%Container{kind: "routine_template"})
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
        highlight: Keyword.get(opts, :highlight, false),
        important: Keyword.get(opts, :important, false),
        new_column: Keyword.get(opts, :new_column, false)
      })

      Enum.with_index(children, 0)
      |> Enum.each(fn {{child_kind, child_attrs}, cpos} ->
        resolved = resolve_slot_name(child_attrs)
        Repo.insert!(struct(Task, Map.merge(
          %{kind: child_kind, container_id: container.id, parent_id: routine_task.id,
            order_key: String.pad_leading(Integer.to_string(cpos), 4, "0"),
            only_tags: [], except_tags: []},
          resolved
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

    test "hint_block with separator child task emits separator key in checklist" do
      seed_template([
        {:hint_block, "Relax", [
          {:separator, %{text: "Bedtime"}},
          {:hint, %{text: "Anime"}}
        ], []}
      ])
      {:ok, saved} = Importer.import_weekly_map(@base_data)

      doc = Builder.from_week(saved.id)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.any?(items, fn
        %{"hint_block" => "Relax", "separator" => "Bedtime"} -> true
        _ -> false
      end), "separator not emitted for hint_block. items=#{inspect(items)}"
    end

    test "week_slots resolved correctly from DB" do
      {:ok, saved} = Importer.import_weekly_map(@base_data)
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

  describe "highlight and important on routine root task" do
    setup do
      seed_template([
        {:routine, "Morning Zen", [{:item, %{text: "Wake up"}}], [highlight: true]},
        {:routine, "Priorities", [{:item, %{text: "Top task"}}], [important: true]}
      ])
      :ok
    end

    test "highlight: true on routine emits highlighted separator in checklist" do
      {:ok, saved} = Importer.import_weekly_map(@base_data)
      doc = Builder.from_week(saved.id)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.any?(items, fn
        %{"text" => "--- Morning Zen ---", "highlight" => true} -> true
        _ -> false
      end), "highlighted routine separator missing from checklist"
    end

    test "important: true on routine emits important separator in checklist" do
      {:ok, saved} = Importer.import_weekly_map(@base_data)
      doc = Builder.from_week(saved.id)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.any?(items, fn
        %{"text" => "--- Priorities ---", "important" => true} -> true
        _ -> false
      end), "important routine separator missing from checklist"
    end
  end

  describe "layout-crammed tag" do
    setup do
      seed_template([{:routine, "Morning", [{:item, %{text: "Wake up"}}], []}])
      :ok
    end

    test "day without layout-crammed has layout: flow in checklist_section" do
      {:ok, saved} = Importer.import_weekly_map(@base_data)
      doc = Builder.from_week(saved.id)
      monday = hd(doc.data["days"])
      assert monday["checklist_section"]["layout"] == "flow"
    end

    test "day with layout-crammed tag has layout: layout-crammed in checklist_section" do
      {:ok, saved} = Importer.import_weekly_map(@base_data)
      add_day_tag(saved, 1, "layout-crammed")
      doc = Builder.from_week(saved.id)
      monday = hd(doc.data["days"])
      assert monday["checklist_section"]["layout"] == "layout-crammed"
    end
  end

  describe "layout-pinned tag" do
    setup do
      seed_template([
        {:routine, "Morning", [{:item, %{text: "Wake up"}}], []},
        {:routine, "Afternoon", [{:item, %{text: "Lunch"}}], [new_column: true]},
        {:routine, "Evening", [{:item, %{text: "Dinner"}}], [new_column: true]}
      ])
      :ok
    end

    test "day without layout-pinned tag ignores new_column markers, uses flow" do
      {:ok, saved} = Importer.import_weekly_map(@base_data)
      doc = Builder.from_week(saved.id)
      monday = hd(doc.data["days"])
      assert monday["checklist_section"]["layout"] == "flow"
    end

    test "day with layout-pinned tag activates layout-pinned" do
      {:ok, saved} = Importer.import_weekly_map(@base_data)
      add_day_tag(saved, 1, "layout-pinned")
      doc = Builder.from_week(saved.id)
      monday = hd(doc.data["days"])
      assert monday["checklist_section"]["layout"] == "layout-pinned"
    end

    test "new_column separator item carries new_column: true only when tag is active" do
      {:ok, saved} = Importer.import_weekly_map(@base_data)
      add_day_tag(saved, 1, "layout-pinned")
      doc = Builder.from_week(saved.id)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.any?(items, fn
        %{"new_column" => true} -> true
        _ -> false
      end), "expected a separator with new_column: true in items, got: #{inspect(items)}"
    end
  end

  describe "exclude-agenda tag" do
    setup do
      seed_template([{:routine, "Morning", [{:item, %{text: "Important thing", highlight: true}}], []}])
      :ok
    end

    test "day without exclude-agenda has day_items when there are agenda-worthy items" do
      {:ok, saved} = Importer.import_weekly_map(@base_data)

      doc = Builder.from_week(saved.id)
      monday = hd(doc.data["days"])
      assert Map.has_key?(monday, "day_items")
    end

    test "day with exclude-agenda tag has no day_items even with agenda-worthy items" do
      {:ok, saved} = Importer.import_weekly_map(@base_data)
      add_day_tag(saved, 1, "exclude-agenda")

      doc = Builder.from_week(saved.id)
      monday = hd(doc.data["days"])
      refute Map.has_key?(monday, "day_items")
    end
  end
end
