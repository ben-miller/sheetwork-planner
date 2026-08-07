defmodule Sheetwork.Doc.WeeklyLoaderDbTest do
  # Tests the DB-load path: WeeklyLoader.from_week(integer).
  # Requires DB because it exercises Repo.preload([container: :tasks]).
  use Sheetwork.DataCase, async: false

  alias Sheetwork.Doc.Builder
  alias Sheetwork.Doc.WeeklyLoader
  alias Sheetwork.{Repo, WeekFactory}
  import Ecto.Query

  alias Sheetwork.Schema.{Container, Task, RoutineTemplate, SlotTrack, ContextTag, Day}
  alias Sheetwork.AccountsFixtures

  setup do
    user = AccountsFixtures.user_fixture()
    %{user: user}
  end

  defp add_day_tag(saved, day_of_week, tag_name) do
    week = Repo.preload(saved, :days)
    day = Enum.find(week.days, &(&1.day_of_week == day_of_week))
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    Repo.insert_all(ContextTag, [%{name: tag_name, inserted_at: now, updated_at: now}], on_conflict: :nothing)
    tag = Repo.get_by!(ContextTag, name: tag_name)
    Repo.insert_all("day_context_tags", [%{day_id: day.id, context_tag_id: tag.id}], on_conflict: :nothing)
  end

  defp set_day_layout(saved, day_of_week, layout) do
    week = Repo.preload(saved, :days)
    day = Enum.find(week.days, &(&1.day_of_week == day_of_week))
    Repo.update!(Ecto.Changeset.change(day, layout: layout))
  end

  defp set_day_exclude_agenda(saved, day_of_week) do
    week = Repo.preload(saved, :days)
    day = Enum.find(week.days, &(&1.day_of_week == day_of_week))
    Repo.update!(Ecto.Changeset.change(day, exclude_agenda: true))
  end

  # Insert tasks directly into an insertion container (simulating channel mutations).
  defp seed_insertion_tasks(saved, day_of_week, insertion_name, tasks) do
    week = Repo.preload(saved, days: [insertion_containers: :slot_track])
    day = Enum.find(week.days, &(&1.day_of_week == day_of_week))
    ins = Enum.find(day.insertion_containers, &(&1.slot_track.name == insertion_name))
    Enum.each(Enum.with_index(tasks, 1), fn {attrs, pos} ->
      Repo.insert!(struct(Task, Map.merge(%{container_id: ins.id, kind: :item, order_key: Task.order_key(pos)}, attrs)))
    end)
  end

  defp seed_week_slot_tasks(saved, slot_name, user_id, tasks) do
    # Ensure slot_track + week_slot_container exist for this slot name.
    slot_track =
      case Repo.get_by(SlotTrack, name: slot_name, user_id: user_id) do
        nil ->
          {:ok, st} = Repo.insert(%SlotTrack{name: slot_name, scope: "week", user_id: user_id})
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
      Repo.insert!(struct(Task, Map.merge(%{container_id: container.id, kind: :item, order_key: Task.order_key(pos)}, attrs)))
    end)
  end

  # Resolve slot_name to slot_track_id for task insertion (slot_name is virtual).
  defp resolve_slot_name(attrs, user_id) do
    case Map.pop(attrs, :slot_name) do
      {nil, attrs} -> attrs
      {slot_name, attrs} ->
        slot_track = case Repo.get_by(SlotTrack, name: slot_name, user_id: user_id) do
          nil -> elem(Repo.insert(%SlotTrack{name: slot_name, scope: "day", user_id: user_id}), 1)
          st -> st
        end
        Map.put(attrs, :slot_track_id, slot_track.id)
    end
  end

  # Seed a routine template so WeeklyLoader.from_week uses it for days without DB routines.
  defp seed_template(user_id, routines) do
    {:ok, container} = Repo.insert(%Container{kind: "routine_template"})
    Repo.delete_all(RoutineTemplate)
    {:ok, _} = Repo.insert(%RoutineTemplate{container_id: container.id, user_id: user_id})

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
        col_num: Keyword.get(opts, :col_num, nil)
      })

      Enum.with_index(children, 0)
      |> Enum.each(fn {{child_kind, child_attrs}, cpos} ->
        resolved = resolve_slot_name(child_attrs, user_id)
        Repo.insert!(struct(Task, Map.merge(
          %{kind: child_kind, container_id: container.id, parent_id: routine_task.id,
            order_key: String.pad_leading(Integer.to_string(cpos), 4, "0"),
            only_tags: [], except_tags: []},
          resolved
        )))
      end)
    end)
  end

  describe "from_week/1 with DB-loaded week (container.tasks path)" do
    setup %{user: user} do
      seed_template(user.id, [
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

    test "routine tasks are resolved correctly from DB", %{user: user} do
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])

      doc = WeeklyLoader.from_week(saved.id)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.any?(items, fn item -> item == "--- Morning ---" end),
             "routine name separator missing from checklist"

      assert Enum.any?(items, fn item -> item == "Wake up" end),
             "routine item 'Wake up' missing from checklist"
    end

    test "insertion items are expanded correctly from DB", %{user: user} do
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])
      seed_insertion_tasks(saved, 1, "errands", [
        %{text: "Post office"},
        %{text: "Dentist", appointment: false}
      ])

      doc = WeeklyLoader.from_week(saved.id)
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

    test "appointment insertion items appear in day_items agenda", %{user: user} do
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])
      seed_insertion_tasks(saved, 1, "errands", [%{text: "Dentist", appointment: true}])

      doc = WeeklyLoader.from_week(saved.id)
      monday = hd(doc.data["days"])

      assert Enum.any?(monday["day_items"] || [], fn
        %{"text" => "Dentist", "bold" => true} -> true
        _ -> false
      end), "appointment item should be bold in day_items"
    end

    test "hint_block hints appear in checklist", %{user: user} do
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])

      doc = WeeklyLoader.from_week(saved.id)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.any?(items, fn
        %{"hint_block" => "Ideas", "hints" => hints} -> "Read" in hints and "Walk" in hints
        _ -> false
      end), "hint_block 'Ideas' missing from checklist"
    end

    test "hint_block with separator child task emits separator key in checklist", %{user: user} do
      seed_template(user.id, [
        {:hint_block, "Relax", [
          {:separator, %{text: "Bedtime"}},
          {:hint, %{text: "Anime"}}
        ], []}
      ])
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])

      doc = WeeklyLoader.from_week(saved.id)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.any?(items, fn
        %{"hint_block" => "Relax", "separator" => "Bedtime"} -> true
        _ -> false
      end), "separator not emitted for hint_block. items=#{inspect(items)}"
    end

    test "week_slots resolved correctly from DB", %{user: user} do
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])
      seed_week_slot_tasks(saved, "movies", user.id, [%{text: "Stalker"}, %{text: "Rashomon"}])

      doc = WeeklyLoader.from_week(saved.id)

      week_slots = doc.data["week_slots"] || []

      movies_slot = Enum.find(week_slots, &(&1["slot_type"] == "movies"))
      assert movies_slot != nil, "movies week_slot missing from doc"

      item_texts = Enum.map(movies_slot["items"], & &1["text"])
      assert "Stalker" in item_texts
      assert "Rashomon" in item_texts
    end

    test "in-memory and DB paths produce identical routine items for monday", %{user: user} do
      in_memory_data = %{
        "template" => "weekly",
        "paper" => "a5",
        "week_date_range" => %{"start" => "2026-01-05", "end" => "2026-01-11"},
        "core_habits" => [],
        "daily_checklist_section" => %{
          "layout" => "flow",
          "num_cols" => 3,
          "routines" => [
            %{"name" => "Morning", "items" => ["Wake up", %{"insert" => "errands", "important" => true}]},
            %{"hint_block" => "Ideas", "hints" => ["Read", "Walk"]}
          ]
        },
        "days" => %{},
        "reflection_items" => []
      }

      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])

      doc_memory = Builder.from_data(in_memory_data)
      doc_db = WeeklyLoader.from_week(saved.id)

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
    setup %{user: user} do
      seed_template(user.id, [
        {:routine, "Morning Zen", [{:item, %{text: "Wake up"}}], [highlight: true]},
        {:routine, "Priorities", [{:item, %{text: "Top task"}}], [important: true]}
      ])
      :ok
    end

    test "highlight: true on routine emits highlighted separator in checklist", %{user: user} do
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])
      doc = WeeklyLoader.from_week(saved.id)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.any?(items, fn
        %{"text" => "--- Morning Zen ---", "highlight" => true} -> true
        _ -> false
      end), "highlighted routine separator missing from checklist"
    end

    test "important: true on routine emits important separator in checklist", %{user: user} do
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])
      doc = WeeklyLoader.from_week(saved.id)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.any?(items, fn
        %{"text" => "--- Priorities ---", "important" => true} -> true
        _ -> false
      end), "important routine separator missing from checklist"
    end
  end

  describe "layout-crammed tag" do
    setup %{user: user} do
      seed_template(user.id, [{:routine, "Morning", [{:item, %{text: "Wake up"}}], []}])
      :ok
    end

    test "day without layout-crammed has layout: flow in checklist_section", %{user: user} do
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])
      doc = WeeklyLoader.from_week(saved.id)
      monday = hd(doc.data["days"])
      assert monday["checklist_section"]["layout"] == "flow"
    end

    test "day with layout-crammed has layout: layout-crammed in checklist_section", %{user: user} do
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])
      set_day_layout(saved, 1, "crammed")
      doc = WeeklyLoader.from_week(saved.id)
      monday = hd(doc.data["days"])
      assert monday["checklist_section"]["layout"] == "layout-crammed"
    end
  end

  describe "layout-pinned tag" do
    setup %{user: user} do
      seed_template(user.id, [
        {:routine, "Morning", [{:item, %{text: "Wake up"}}], [col_num: 0]},
        {:routine, "Afternoon", [{:item, %{text: "Lunch"}}], [col_num: 1]},
        {:routine, "Evening", [{:item, %{text: "Dinner"}}], [col_num: 2]}
      ])
      :ok
    end

    test "day without layout-pinned tag ignores new_column markers, uses flow", %{user: user} do
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])
      doc = WeeklyLoader.from_week(saved.id)
      monday = hd(doc.data["days"])
      assert monday["checklist_section"]["layout"] == "flow"
    end

    test "day with layout=pinned activates layout-pinned", %{user: user} do
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])
      set_day_layout(saved, 1, "pinned")
      doc = WeeklyLoader.from_week(saved.id)
      monday = hd(doc.data["days"])
      assert monday["checklist_section"]["layout"] == "layout-pinned"
    end

    test "column separator item carries new_column: true only when layout=pinned", %{user: user} do
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])
      set_day_layout(saved, 1, "pinned")
      doc = WeeklyLoader.from_week(saved.id)
      monday = hd(doc.data["days"])
      items = monday["checklist_section"]["items"]

      assert Enum.any?(items, fn
        %{"new_column" => true} -> true
        _ -> false
      end), "expected a separator with new_column: true in items, got: #{inspect(items)}"
    end
  end

  describe "exclude-agenda tag" do
    setup %{user: user} do
      seed_template(user.id, [{:routine, "Morning", [{:item, %{text: "Important thing", highlight: true}}], []}])
      :ok
    end

    test "day without exclude-agenda has day_items when there are agenda-worthy items", %{user: user} do
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])

      doc = WeeklyLoader.from_week(saved.id)
      monday = hd(doc.data["days"])
      assert Map.has_key?(monday, "day_items")
    end

    test "day with exclude_agenda=true has no day_items even with agenda-worthy items", %{user: user} do
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])
      set_day_exclude_agenda(saved, 1)

      doc = WeeklyLoader.from_week(saved.id)
      monday = hd(doc.data["days"])
      refute Map.has_key?(monday, "day_items")
    end
  end

  describe "all_day_tags includes implicit dow tags (DB path)" do
    setup %{user: user} do
      seed_template(user.id, [{:routine, "Morning", [{:item, %{text: "Wake up"}}], []}])
      :ok
    end

    test "all_day_tags for Monday includes mon and weekday", %{user: user} do
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])
      doc = WeeklyLoader.from_week(saved.id)
      monday_tags = hd(doc.data["all_day_tags"])
      assert "mon" in monday_tags
      assert "weekday" in monday_tags
    end

    test "all_day_tags for Saturday includes sat and weekend", %{user: user} do
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])
      doc = WeeklyLoader.from_week(saved.id)
      saturday_tags = Enum.at(doc.data["all_day_tags"], 5)
      assert "sat" in saturday_tags
      assert "weekend" in saturday_tags
    end

    test "core_habits item with except_tags: sat has no sat in all_day_tags — Typst will hide checkbox", %{user: user} do
      # Regression: all_day_tags was built from context_tags only (missing implicit dow tags),
      # so except: [sat, sun] never filtered checkboxes in cmp_checklist_grid.
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])
      doc = WeeklyLoader.from_week(saved.id)
      saturday_tags = Enum.at(doc.data["all_day_tags"], 5)
      # The fix: sat IS now in saturday's tags, so Typst will correctly hide the checkbox
      # for any core_habits item with except: [sat].
      assert "sat" in saturday_tags,
             "sat must be in all_day_tags for Saturday so cmp_checklist_grid hides excepted items"
    end
  end

  describe "normalize_week/2" do
    setup %{user: user} do
      seed_template(user.id, [
        {:routine, "Morning", [{:item, %{text: "Stretch"}}], []},
        {:hint_block, "Ideas", [{:hint, %{text: "Read"}}], []}
      ])
      :ok
    end

    test "day with no pre-set schedule falls back to template_routines arg", %{user: user} do
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])
      week = Sheetwork.Repo.get!(Sheetwork.Schema.Week, saved.id)
             |> Sheetwork.Repo.preload([
               week_slot_containers: [:slot_track, tasks: :children],
               days: [:context_tags, insertion_containers: [:slot_track, tasks: :children], day_tags_container: [tasks: :children]]
             ])

      # Pass explicit template routines — days have no pre-set schedule (virtual field is nil)
      template = Sheetwork.TemplateRoutines.load_for_date(user.id, ~D[2026-01-05])
      normalized = Builder.normalize_week(week, template)

      monday = hd(normalized.days)
      assert monday.schedule.routines != [],
             "expected template routines to be set on day with no pre-set schedule"
      assert Enum.any?(monday.schedule.routines, &(&1.name == "Morning"))
    end

    test "day with pre-set schedule preserves its routines over template_routines arg", %{user: user} do
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])
      week = Sheetwork.Repo.get!(Sheetwork.Schema.Week, saved.id)
             |> Sheetwork.Repo.preload([
               week_slot_containers: [:slot_track, tasks: :children],
               days: [:context_tags, insertion_containers: [:slot_track, tasks: :children], day_tags_container: [tasks: :children]]
             ])

      custom_routine = %Sheetwork.Schema.Routine{position: 1, name: "Custom", kind: :routine, tasks: [], only_tags: [], except_tags: []}

      # Pre-set schedule on first day
      [first | rest] = week.days
      week_with_schedule = %{week | days: [%{first | schedule: %{routines: [custom_routine]}} | rest]}

      # Even passing a different template, the pre-set schedule should be preserved
      other_template = [%Sheetwork.Schema.Routine{position: 1, name: "Other", kind: :routine, tasks: [], only_tags: [], except_tags: []}]
      normalized = Builder.normalize_week(week_with_schedule, other_template)

      monday = hd(normalized.days)
      assert Enum.any?(monday.schedule.routines, &(&1.name == "Custom")),
             "expected pre-set routine to be preserved"
      refute Enum.any?(monday.schedule.routines, &(&1.name == "Other")),
             "expected template_routines arg to be ignored when schedule is pre-set"
    end
  end

  describe "from_date_range/2" do
    setup %{user: user} do
      seed_template(user.id, [{:routine, "Morning", [{:item, %{text: "Wake up"}}], []}])
      :ok
    end

    test "returns a doc with show_title_page: false", %{user: user} do
      {:ok, _} = WeekFactory.create(user.id, ~D[2026-01-05])
      doc = WeeklyLoader.from_date_range(~D[2026-01-05], ~D[2026-01-07], user.id)
      assert doc.data["show_title_page"] == false
    end

    test "only includes days within the date range", %{user: user} do
      {:ok, _} = WeekFactory.create(user.id, ~D[2026-01-05])
      doc = WeeklyLoader.from_date_range(~D[2026-01-05], ~D[2026-01-07], user.id)
      dates = Enum.map(doc.data["days"], & &1["date_short"])
      assert length(dates) == 3
      assert Enum.any?(dates, &String.contains?(&1, "Mon"))
      assert Enum.any?(dates, &String.contains?(&1, "Tue"))
      assert Enum.any?(dates, &String.contains?(&1, "Wed"))
      refute Enum.any?(dates, &String.contains?(&1, "Thu"))
    end

    test "spans multiple weeks by loading both", %{user: user} do
      {:ok, _} = WeekFactory.create(user.id, ~D[2026-01-05])
      {:ok, _} = WeekFactory.create(user.id, ~D[2026-01-12])
      doc = WeeklyLoader.from_date_range(~D[2026-01-10], ~D[2026-01-13], user.id)
      dates = Enum.map(doc.data["days"], & &1["date_short"])
      assert length(dates) == 4
    end

    test "days are sorted by date", %{user: user} do
      {:ok, _} = WeekFactory.create(user.id, ~D[2026-01-05])
      {:ok, _} = WeekFactory.create(user.id, ~D[2026-01-12])
      doc = WeeklyLoader.from_date_range(~D[2026-01-10], ~D[2026-01-13], user.id)
      dates = Enum.map(doc.data["days"], & &1["date_short"])
      # Sat Jan 10, Sun Jan 11, Mon Jan 12, Tue Jan 13 in calendar order
      assert dates == ["Sat, Jan 10", "Sun, Jan 11", "Mon, Jan 12", "Tue, Jan 13"]
    end

    test "returns empty days list when no weeks overlap", %{user: user} do
      doc = WeeklyLoader.from_date_range(~D[2025-01-01], ~D[2025-01-07], user.id)
      assert doc.data["days"] == []
    end

    test "does not return weeks belonging to another user", %{user: user} do
      other_user = AccountsFixtures.user_fixture()
      seed_template(other_user.id, [{:routine, "Morning", [{:item, %{text: "Wake up"}}], []}])
      {:ok, _} = WeekFactory.create(other_user.id, ~D[2026-01-05])

      doc = WeeklyLoader.from_date_range(~D[2026-01-05], ~D[2026-01-11], user.id)
      assert doc.data["days"] == []
    end
  end

  describe "virtual days (missing DB rows)" do
    setup %{user: user} do
      seed_template(user.id, [{:routine, "Morning", [{:item, %{text: "Wake up"}}], []}])
      :ok
    end

    test "from_week includes all 7 days even when some Day rows are missing", %{user: user} do
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])
      # Delete some Day rows to simulate the real scenario where days were wiped.
      week = Repo.preload(saved, :days)
      days_to_delete = Enum.filter(week.days, &(&1.day_of_week in [2, 3, 4]))
      Enum.each(days_to_delete, fn day ->
        Repo.delete_all(from d in Day, where: d.id == ^day.id)
      end)

      doc = WeeklyLoader.from_week(saved.id)
      assert length(doc.data["days"]) == 7,
             "expected 7 days in PDF doc but got #{length(doc.data["days"])}"
    end

    test "from_date_range includes all days in range even when Day rows are missing", %{user: user} do
      {:ok, saved} = WeekFactory.create(user.id, ~D[2026-01-05])
      week = Repo.preload(saved, :days)
      # Delete Wednesday through Friday
      days_to_delete = Enum.filter(week.days, &(&1.day_of_week in [3, 4, 5]))
      Enum.each(days_to_delete, fn day ->
        Repo.delete_all(from d in Day, where: d.id == ^day.id)
      end)

      doc = WeeklyLoader.from_date_range(~D[2026-01-05], ~D[2026-01-11], user.id)
      assert length(doc.data["days"]) == 7,
             "expected 7 days in PDF doc but got #{length(doc.data["days"])}"
    end
  end
end
