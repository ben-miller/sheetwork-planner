defmodule Sheetwork.SchedulingTest do
  use ExUnit.Case, async: true

  alias Sheetwork.Scheduling
  alias Sheetwork.Scheduling.{ResolvedWeek, ResolvedDay}
  alias Sheetwork.Schema.{Week, Day, Routine, Task, Container, SlotTrack, ContextTag}

  # ── Helpers ──────────────────────────────────────────────────────────────────

  defp make_task(attrs) do
    struct(Task, Map.merge(%{
      kind: :item,
      text: "task",
      order_key: "0001",
      important: false,
      appointment: false,
      core_task: false,
      highlight: false,
      only_tags: [],
      except_tags: [],
      only_insert: [],
      satisfies: [],
      applies: [],
      children: [],
      slot_name: nil,
      short_name: nil
    }, attrs))
  end

  defp make_routine(attrs) do
    struct(Routine, Map.merge(%{
      id: nil,
      name: "Routine",
      kind: :routine,
      position: 1,
      only_tags: [],
      except_tags: [],
      separator: nil,
      tasks: []
    }, attrs))
  end

  # Deterministic fake slot_track_id from name (no DB needed in unit tests).
  defp fake_track_id(name), do: :erlang.phash2(name, 1_000_000)

  defp make_insertion(attrs) do
    name = attrs[:name] || "slot"
    display_name = attrs[:display_name]
    id = fake_track_id(name)
    slot_track = %SlotTrack{id: id, name: name, display_name: display_name, scope: "day"}
    struct(Container, %{
      id: nil,
      kind: "insertion",
      slot_track_id: id,
      slot_track: slot_track,
      tasks: attrs[:tasks] || []
    })
  end

  # Use make_slot_task for :slot tasks so slot_track_id is set to match insertions.
  defp make_slot_task(attrs) do
    slot_name = attrs[:slot_name]
    id = if slot_name, do: fake_track_id(slot_name), else: nil
    make_task(Map.put(attrs, :slot_track_id, id))
  end

  defp make_day(attrs) do
    {tags, rest} = Map.pop(attrs, :tag_names, [])
    tag_structs = Enum.map(tags, &%ContextTag{name: &1})

    defaults = %{
      id: nil,
      date: ~D[2026-03-09],
      day_of_week: 1,
      context_tags: tag_structs,
      insertion_containers: [],
      day_tags_container: nil,
      schedule: %{routines: []}
    }

    struct(Day, Map.merge(defaults, rest))
  end

  defp make_week(days, opts \\ []) do
    struct(Week, %{
      id: nil,
      start_date: ~D[2026-03-09],
      end_date: ~D[2026-03-15],
      config: %{},
      quote: nil,
      days: days,
      reflection_prompts: Keyword.get(opts, :reflection_prompts, []),
      week_slot_containers: Keyword.get(opts, :week_slot_containers, [])
    })
  end

  # ── matches_tags?/2 ───────────────────────────────────────────────────────────

  describe "matches_tags?/2" do
    test "no constraints → always passes" do
      item = make_task(%{only_tags: [], except_tags: []})
      assert Scheduling.matches_tags?(item, MapSet.new(["gym"]))
      assert Scheduling.matches_tags?(item, MapSet.new())
    end

    test "only_tags: passes when tag present" do
      item = make_task(%{only_tags: ["gym"], except_tags: []})
      assert Scheduling.matches_tags?(item, MapSet.new(["gym", "mon"]))
    end

    test "only_tags: fails when tag absent" do
      item = make_task(%{only_tags: ["gym"], except_tags: []})
      refute Scheduling.matches_tags?(item, MapSet.new(["mon"]))
    end

    test "except_tags: fails when excluded tag present" do
      item = make_task(%{only_tags: [], except_tags: ["easy-day"]})
      refute Scheduling.matches_tags?(item, MapSet.new(["easy-day"]))
    end

    test "except_tags: passes when excluded tag absent" do
      item = make_task(%{only_tags: [], except_tags: ["easy-day"]})
      assert Scheduling.matches_tags?(item, MapSet.new(["gym"]))
    end

    test "only + except: both must pass" do
      item = make_task(%{only_tags: ["gym"], except_tags: ["easy-day"]})
      # has gym but also easy-day → fails
      refute Scheduling.matches_tags?(item, MapSet.new(["gym", "easy-day"]))
      # has gym, no easy-day → passes
      assert Scheduling.matches_tags?(item, MapSet.new(["gym"]))
    end
  end

  # ── resolve_day/2 ─────────────────────────────────────────────────────────────

  describe "resolve_day/2" do
    test "returns a ResolvedDay struct" do
      day = make_day(%{})
      assert %ResolvedDay{} = Scheduling.resolve_day(day)
    end

    test "builds tag_set from day tags" do
      day = make_day(%{tag_names: ["gym", "mon"]})
      rd = Scheduling.resolve_day(day)
      assert MapSet.member?(rd.tag_set, "gym")
      assert MapSet.member?(rd.tag_set, "mon")
    end

    test "routines sorted by position regardless of input order" do
      r1 = make_routine(%{name: "Later", position: 2, tasks: []})
      r2 = make_routine(%{name: "First", position: 1, tasks: []})
      day = make_day(%{schedule: %{routines: [r1, r2]}})
      rd = Scheduling.resolve_day(day)
      positions = Enum.map(rd.routines, & &1.position)
      assert positions == [1, 2]
    end

    test "Core Habits routine excluded" do
      core = make_routine(%{name: "Core Habits", kind: :core_habits, position: 1})
      other = make_routine(%{name: "Morning", position: 2})
      day = make_day(%{schedule: %{routines: [core, other]}})
      rd = Scheduling.resolve_day(day)
      names = Enum.map(rd.routines, & &1.name)
      refute "Core Habits" in names
      assert "Morning" in names
    end

    test "Reflection routine included (no special treatment)" do
      refl = make_routine(%{name: "Reflection", position: 1})
      day = make_day(%{schedule: %{routines: [refl]}})
      rd = Scheduling.resolve_day(day)
      assert Enum.map(rd.routines, & &1.name) == ["Reflection"]
    end

    test "routine filtered out when day tags don't match only_tags" do
      r = make_routine(%{name: "Gym", only_tags: ["special"], position: 1})
      day = make_day(%{tag_names: ["mon"], schedule: %{routines: [r]}})
      rd = Scheduling.resolve_day(day)
      assert rd.routines == []
    end

    test "routine included when except_tags not present" do
      r = make_routine(%{name: "Regular", except_tags: ["night-out"], position: 1})
      day = make_day(%{tag_names: ["mon"], schedule: %{routines: [r]}})
      rd = Scheduling.resolve_day(day)
      assert length(rd.routines) == 1
    end

    test "tasks within routine sorted by order_key" do
      t1 = make_task(%{text: "B", order_key: "0002"})
      t2 = make_task(%{text: "A", order_key: "0001"})
      r = make_routine(%{name: "Morning", position: 1, tasks: [t1, t2]})
      day = make_day(%{schedule: %{routines: [r]}})
      rd = Scheduling.resolve_day(day)
      [resolved_routine] = rd.routines
      assert Enum.map(resolved_routine.tasks, & &1.text) == ["A", "B"]
    end

    test "task filtered out by tag mismatch" do
      t = make_task(%{text: "Gym", only_tags: ["special"], order_key: "0001"})
      r = make_routine(%{name: "Morning", position: 1, tasks: [t]})
      day = make_day(%{tag_names: ["mon"], schedule: %{routines: [r]}})
      rd = Scheduling.resolve_day(day)
      [resolved_routine] = rd.routines
      assert resolved_routine.tasks == []
    end

    test "reflection_items filtered by day tags" do
      prompts = [
        make_task(%{text: "Always here", only_tags: [], except_tags: []}),
        make_task(%{text: "Weekend only", only_tags: ["weekend"], except_tags: []})
      ]

      day_mon = make_day(%{tag_names: ["mon"]})
      rd_mon = Scheduling.resolve_day(day_mon, prompts)
      assert "Always here" in rd_mon.reflection_items
      refute "Weekend only" in rd_mon.reflection_items

      day_sat = make_day(%{tag_names: ["sat", "weekend"]})
      rd_sat = Scheduling.resolve_day(day_sat, prompts)
      assert "Weekend only" in rd_sat.reflection_items
    end
  end

  # ── Implicit day-of-week tags ─────────────────────────────────────────────────

  describe "implicit day-of-week tags in resolve_day/2" do
    test "routine with only: [mon] resolves on day_of_week 1 without context_tag" do
      r = make_routine(%{name: "Monday only", only_tags: ["mon"], position: 1})
      day = make_day(%{day_of_week: 1, schedule: %{routines: [r]}})
      rd = Scheduling.resolve_day(day)
      assert Enum.map(rd.routines, & &1.name) == ["Monday only"]
    end

    test "routine with only: [weekday] resolves on day_of_week 3 without context_tag" do
      r = make_routine(%{name: "Weekday", only_tags: ["weekday"], position: 1})
      day = make_day(%{day_of_week: 3, date: ~D[2026-03-11], schedule: %{routines: [r]}})
      rd = Scheduling.resolve_day(day)
      assert Enum.map(rd.routines, & &1.name) == ["Weekday"]
    end

    test "routine with only: [weekend] resolves on day_of_week 6 without context_tag" do
      r = make_routine(%{name: "Weekend", only_tags: ["weekend"], position: 1})
      day = make_day(%{day_of_week: 6, date: ~D[2026-03-14], schedule: %{routines: [r]}})
      rd = Scheduling.resolve_day(day)
      assert Enum.map(rd.routines, & &1.name) == ["Weekend"]
    end

    test "routine with only: [weekend] is excluded on day_of_week 1" do
      r = make_routine(%{name: "Weekend", only_tags: ["weekend"], position: 1})
      day = make_day(%{day_of_week: 1, schedule: %{routines: [r]}})
      rd = Scheduling.resolve_day(day)
      assert rd.routines == []
    end
  end

  # ── Slot expansion ────────────────────────────────────────────────────────────

  describe "slot expansion in resolve_day/2" do
    test ":slot task replaced with insertion tasks" do
      slot_task = make_slot_task(%{kind: :slot, slot_name: "errands", order_key: "0001", text: nil})
      ins_task = make_task(%{text: "Mail slip", order_key: "0001"})
      ins = make_insertion(%{name: "errands", tasks: [ins_task]})
      r = make_routine(%{name: "Morning", position: 1, tasks: [slot_task]})
      day = make_day(%{insertion_containers: [ins], schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      [routine] = rd.routines
      assert length(routine.tasks) == 1
      [expanded] = routine.tasks
      assert expanded.text == "Mail slip"
      assert expanded.kind == :item
    end

    test ":slot task with display_name inlines items (display_name no longer wraps)" do
      slot_task = make_slot_task(%{kind: :slot, slot_name: "errands", order_key: "0001", text: nil})
      ins_task = make_task(%{text: "Mail slip", order_key: "0001"})
      ins = make_insertion(%{name: "errands", display_name: "Errands", tasks: [ins_task]})
      r = make_routine(%{name: "Morning", position: 1, tasks: [slot_task]})
      day = make_day(%{insertion_containers: [ins], schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      [routine] = rd.routines
      assert length(routine.tasks) == 1
      [expanded] = routine.tasks
      assert expanded.text == "Mail slip"
      assert expanded.kind == :item
    end

    test "nested :slot inside :item children expands inline" do
      ins_task = make_task(%{text: "Buy milk", order_key: "0001"})
      ins = make_insertion(%{name: "errands", tasks: [ins_task]})
      slot_child = make_slot_task(%{kind: :slot, slot_name: "errands", order_key: "0001", text: nil})
      parent_item = make_task(%{kind: :item, text: "Morning routine", order_key: "0001", children: [slot_child]})
      r = make_routine(%{name: "Morning", position: 1, tasks: [parent_item]})
      day = make_day(%{insertion_containers: [ins], schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      [routine] = rd.routines
      [parent] = routine.tasks
      assert parent.text == "Morning routine"
      assert length(parent.children) == 1
      assert hd(parent.children).text == "Buy milk"
    end

    test "hide_when_empty: true hides parent when slot children expand to empty" do
      ins = make_insertion(%{name: "errands", tasks: []})
      slot_child = make_slot_task(%{kind: :slot, slot_name: "errands", order_key: "0001", text: nil})
      parent_item = make_task(%{kind: :item, text: "Kichijoji", hide_when_empty: true, order_key: "0001", children: [slot_child]})
      r = make_routine(%{name: "Morning", position: 1, tasks: [parent_item]})
      day = make_day(%{insertion_containers: [ins], schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      [routine] = rd.routines
      assert routine.tasks == []
    end

    test "hide_when_empty: true keeps parent with children when slot non-empty" do
      ins_task = make_task(%{text: "Buy milk", order_key: "0001"})
      ins = make_insertion(%{name: "errands", tasks: [ins_task]})
      slot_child = make_slot_task(%{kind: :slot, slot_name: "errands", order_key: "0001", text: nil})
      parent_item = make_task(%{kind: :item, text: "Kichijoji", hide_when_empty: true, order_key: "0001", children: [slot_child]})
      r = make_routine(%{name: "Morning", position: 1, tasks: [parent_item]})
      day = make_day(%{insertion_containers: [ins], schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      [routine] = rd.routines
      assert length(routine.tasks) == 1
      [parent] = routine.tasks
      assert parent.text == "Kichijoji"
      assert length(parent.children) == 1
      assert hd(parent.children).text == "Buy milk"
    end

    test "hide_when_empty: false (default) keeps parent with expanded children" do
      ins_task = make_task(%{text: "Buy milk", order_key: "0001"})
      ins = make_insertion(%{name: "errands", tasks: [ins_task]})
      slot_child = make_slot_task(%{kind: :slot, slot_name: "errands", order_key: "0001", text: nil})
      parent_item = make_task(%{kind: :item, text: "Morning routine", hide_when_empty: false, order_key: "0001", children: [slot_child]})
      r = make_routine(%{name: "Morning", position: 1, tasks: [parent_item]})
      day = make_day(%{insertion_containers: [ins], schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      [routine] = rd.routines
      assert length(routine.tasks) == 1
      [parent] = routine.tasks
      assert parent.text == "Morning routine"
      assert length(parent.children) == 1
      assert hd(parent.children).text == "Buy milk"
    end

    test ":slot task with empty/missing insertion → empty list" do
      slot_task = make_slot_task(%{kind: :slot, slot_name: "errands", order_key: "0001", text: nil})
      r = make_routine(%{name: "Morning", position: 1, tasks: [slot_task]})
      day = make_day(%{insertion_containers: [], schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      [routine] = rd.routines
      assert routine.tasks == []
    end

    test ":slot task important flag propagates to insertion tasks" do
      slot_task = make_slot_task(%{kind: :slot, slot_name: "errands", important: true, order_key: "0001", text: nil})
      ins_task = make_task(%{text: "Buy milk", order_key: "0001", important: false})
      ins = make_insertion(%{name: "errands", tasks: [ins_task]})
      r = make_routine(%{name: "Morning", position: 1, tasks: [slot_task]})
      day = make_day(%{insertion_containers: [ins], schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      [routine] = rd.routines
      [expanded] = routine.tasks
      assert expanded.important == true
    end
  end

  # ── Agenda items ──────────────────────────────────────────────────────────────

  describe "agenda_items in resolve_day/2" do
    test "bold insertion task produces bold agenda item" do
      slot_task = make_slot_task(%{kind: :slot, slot_name: "appointments", order_key: "0001", text: nil})
      appt_task = make_task(%{text: "Doctor", appointment: true, order_key: "0001"})
      ins = make_insertion(%{name: "appointments", tasks: [appt_task]})
      r = make_routine(%{name: "Morning", position: 1, tasks: [slot_task]})
      day = make_day(%{insertion_containers: [ins], schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      assert [%{text: "Doctor", bold: true}] = rd.agenda_items
    end

    test "regular insertion task produces non-bold agenda item" do
      slot_task = make_slot_task(%{kind: :slot, slot_name: "errands", order_key: "0001", text: nil})
      errand = make_task(%{text: "Groceries", order_key: "0001"})
      ins = make_insertion(%{name: "errands", tasks: [errand]})
      r = make_routine(%{name: "Morning", position: 1, tasks: [slot_task]})
      day = make_day(%{insertion_containers: [ins], schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      assert [%{text: "Groceries", bold: false}] = rd.agenda_items
    end

    test "highlighted :item task produces bold agenda item" do
      t = make_task(%{text: "Important meeting", highlight: true, order_key: "0001"})
      r = make_routine(%{name: "Morning", position: 1, tasks: [t]})
      day = make_day(%{schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      assert [%{text: "Important meeting", bold: true}] = rd.agenda_items
    end

    test "plain :item task produces no agenda item" do
      t = make_task(%{text: "Wash dishes", order_key: "0001"})
      r = make_routine(%{name: "Morning", position: 1, tasks: [t]})
      day = make_day(%{schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      assert rd.agenda_items == []
    end

    test "only_insert task excluded from agenda when insertion is empty" do
      t = make_task(%{text: "Cook", highlight: true, only_insert: ["cook_dinner"], order_key: "0001"})
      r = make_routine(%{name: "Evening", position: 1, tasks: [t]})
      empty_ins = make_insertion(%{name: "cook_dinner", tasks: []})
      day = make_day(%{insertion_containers: [empty_ins], schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      assert rd.agenda_items == []
    end

    test "only_insert task included in agenda when insertion has items" do
      t = make_task(%{text: "Cook", highlight: true, only_insert: ["cook_dinner"], order_key: "0001"})
      r = make_routine(%{name: "Evening", position: 1, tasks: [t]})
      ins = make_insertion(%{name: "cook_dinner", tasks: [make_task(%{text: "Pasta", order_key: "0001"})]})
      day = make_day(%{insertion_containers: [ins], schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      assert [%{text: "Cook", bold: true}] = rd.agenda_items
    end

    test "slot nested inside plain :item appears in agenda" do
      slot_child = make_slot_task(%{kind: :slot, slot_name: "cook_dinner", order_key: "0001", text: nil})
      item = make_task(%{text: "Cook", children: [slot_child], order_key: "0001"})
      appt = make_task(%{text: "Rice", appointment: true, order_key: "0001"})
      ins = make_insertion(%{name: "cook_dinner", tasks: [appt]})
      r = make_routine(%{name: "Evening", position: 1, tasks: [item]})
      day = make_day(%{insertion_containers: [ins], schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      assert [%{text: "Rice", bold: true}] = rd.agenda_items
    end

    test "slot nested inside plain :item with non-bold tasks appears in agenda" do
      slot_child = make_slot_task(%{kind: :slot, slot_name: "cook_dinner", order_key: "0001", text: nil})
      item = make_task(%{text: "Cook", children: [slot_child], order_key: "0001"})
      task = make_task(%{text: "Rice", order_key: "0001"})
      ins = make_insertion(%{name: "cook_dinner", tasks: [task]})
      r = make_routine(%{name: "Evening", position: 1, tasks: [item]})
      day = make_day(%{insertion_containers: [ins], schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      assert [%{text: "Rice", bold: false}] = rd.agenda_items
    end

    test "routine with highlight: true adds routine name as bold agenda item" do
      t = make_task(%{text: "Meditate", order_key: "0001"})
      r = make_routine(%{name: "Morning Zen", position: 1, tasks: [t], highlight: true})
      day = make_day(%{schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      assert Enum.any?(rd.agenda_items, &(&1 == %{text: "Morning Zen", bold: true}))
    end

    test "routine with important: true adds routine name as bold agenda item" do
      t = make_task(%{text: "Review goals", order_key: "0001"})
      r = make_routine(%{name: "Priorities", position: 1, tasks: [t], important: true})
      day = make_day(%{schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      assert Enum.any?(rd.agenda_items, &(&1 == %{text: "Priorities", bold: true}))
    end

    test "routine with highlight: true but no tasks does not appear in agenda" do
      r = make_routine(%{name: "Empty Zen", position: 1, tasks: [], highlight: true})
      day = make_day(%{schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      refute Enum.any?(rd.agenda_items, &(&1.text == "Empty Zen"))
    end

    test "only_insert does not remove slot from slot_order — slot always available for drop" do
      slot = make_slot_task(%{kind: :slot, slot_name: "cook_dinner", only_insert: ["cook_dinner"], order_key: "0001", text: nil})
      r = make_routine(%{name: "Evening", position: 1, tasks: [slot]})
      empty_ins = make_insertion(%{name: "cook_dinner", tasks: []})
      day = make_day(%{insertion_containers: [empty_ins], schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      assert rd.slot_order == ["cook_dinner"]
    end
  end

  # ── Slot order ────────────────────────────────────────────────────────────────

  describe "slot_order in resolve_day/2" do
    test "slot names collected in routine/task order" do
      t1 = make_slot_task(%{kind: :slot, slot_name: "errands", order_key: "0001", text: nil})
      t2 = make_slot_task(%{kind: :slot, slot_name: "appointments", order_key: "0002", text: nil})
      r = make_routine(%{name: "Morning", position: 1, tasks: [t1, t2]})
      day = make_day(%{insertion_containers: [], schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      assert rd.slot_order == ["errands", "appointments"]
    end

    test "nested slot with only_tags is excluded from slot_order when tag absent" do
      # Regression: slot tasks nested inside an item were not re-checked for tag filtering.
      # A `insert: shibuya_am only: [shibuya]` nested inside a "Go Out" item should NOT
      # appear in slot_order on a day without the `shibuya` tag.
      shibuya_slot = make_slot_task(%{kind: :slot, slot_name: "shibuya_am", only_tags: ["shibuya"], order_key: "0002", text: nil})
      kichijoji_slot = make_slot_task(%{kind: :slot, slot_name: "kichijoji_am", only_tags: [], order_key: "0001", text: nil})
      go_out_item = make_task(%{kind: :item, text: "Go Out", order_key: "0001", only_tags: [], children: [kichijoji_slot, shibuya_slot]})
      r = make_routine(%{name: "Routine", position: 1, tasks: [go_out_item]})
      day = make_day(%{tag_names: ["day-out"], insertion_containers: [], schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      assert "kichijoji_am" in rd.slot_order
      refute "shibuya_am" in rd.slot_order
    end

    test "full_slot_order includes tag-filtered slots absent from slot_order" do
      shibuya_slot = make_slot_task(%{kind: :slot, slot_name: "shibuya_am", only_tags: ["shibuya"], order_key: "0002", text: nil})
      kichijoji_slot = make_slot_task(%{kind: :slot, slot_name: "kichijoji_am", only_tags: [], order_key: "0001", text: nil})
      go_out_item = make_task(%{kind: :item, text: "Go Out", order_key: "0001", only_tags: [], children: [kichijoji_slot, shibuya_slot]})
      r = make_routine(%{name: "Routine", position: 1, tasks: [go_out_item]})
      day = make_day(%{tag_names: ["day-out"], insertion_containers: [], schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      refute "shibuya_am" in rd.slot_order
      assert "shibuya_am" in rd.full_slot_order
      assert "kichijoji_am" in rd.full_slot_order
      # ordering preserved: kichijoji before shibuya
      assert Enum.find_index(rd.full_slot_order, &(&1 == "kichijoji_am")) <
               Enum.find_index(rd.full_slot_order, &(&1 == "shibuya_am"))
    end

    test "full_slot_order includes slots from routines filtered out at routine level" do
      # Regression: night_out slot was inside a routine with only: [night-out].
      # When that tag was removed from the day, the routine was filtered, and the slot
      # vanished from full_slot_order, hiding a container that still had tasks.
      night_slot = make_slot_task(%{kind: :slot, slot_name: "night_out", only_tags: [], order_key: "0001", text: nil})
      night_routine = make_routine(%{name: "Night Out", position: 1, only_tags: ["night-out"], tasks: [night_slot]})
      morning_slot = make_slot_task(%{kind: :slot, slot_name: "morning_tasks", only_tags: [], order_key: "0001", text: nil})
      morning_routine = make_routine(%{name: "Morning", position: 2, only_tags: [], tasks: [morning_slot]})

      # Day does NOT have "night-out" tag — night_routine is filtered out
      day = make_day(%{tag_names: [], insertion_containers: [], schedule: %{routines: [night_routine, morning_routine]}})

      rd = Scheduling.resolve_day(day)
      refute "night_out" in rd.slot_order
      assert "night_out" in rd.full_slot_order
      assert "morning_tasks" in rd.full_slot_order
    end

    test "nested slot with only_tags is included when tag present" do
      shibuya_slot = make_slot_task(%{kind: :slot, slot_name: "shibuya_am", only_tags: ["shibuya"], order_key: "0002", text: nil})
      go_out_item = make_task(%{kind: :item, text: "Go Out", order_key: "0001", only_tags: [], children: [shibuya_slot]})
      r = make_routine(%{name: "Routine", position: 1, tasks: [go_out_item]})
      day = make_day(%{tag_names: ["shibuya", "day-out"], insertion_containers: [], schedule: %{routines: [r]}})

      rd = Scheduling.resolve_day(day)
      assert "shibuya_am" in rd.slot_order
    end
  end

  # ── Template-injected routines ────────────────────────────────────────────────
  # WeekSerializer adapts template Task structs into %Routine{} before calling
  # resolve_day, so Scheduling stays pure. These tests verify that the scheduling
  # logic works correctly with injected template routines.

  describe "resolve_day/2 with template-injected routines" do
    test "template routine injected into schedule is resolved correctly" do
      template_routine = make_routine(%{
        name: "Morning",
        position: 0,
        tasks: [make_task(%{text: "Wake up", order_key: "0001"})]
      })
      day = make_day(%{schedule: %{routines: [template_routine]}})

      rd = Scheduling.resolve_day(day)
      assert length(rd.routines) == 1
      [resolved] = rd.routines
      assert resolved.name == "Morning"
      assert length(resolved.tasks) == 1
      assert hd(resolved.tasks).text == "Wake up"
    end

    test "template routine excluded by only_tags when tag absent" do
      template_routine = make_routine(%{
        name: "Gym Block",
        position: 0,
        only_tags: ["gym"],
        tasks: [make_task(%{text: "Lift", order_key: "0001"})]
      })
      day = make_day(%{tag_names: ["mon"], schedule: %{routines: [template_routine]}})

      rd = Scheduling.resolve_day(day)
      assert rd.routines == []
    end

    test "template routine included when only_tags match" do
      template_routine = make_routine(%{
        name: "Gym Block",
        position: 0,
        only_tags: ["gym"],
        tasks: [make_task(%{text: "Lift", order_key: "0001"})]
      })
      day = make_day(%{tag_names: ["gym", "mon"], schedule: %{routines: [template_routine]}})

      rd = Scheduling.resolve_day(day)
      assert length(rd.routines) == 1
    end

    test "template routine excluded by except_tags" do
      template_routine = make_routine(%{
        name: "Evening",
        position: 0,
        except_tags: ["night-out"],
        tasks: []
      })
      day = make_day(%{tag_names: ["night-out"], schedule: %{routines: [template_routine]}})

      rd = Scheduling.resolve_day(day)
      assert rd.routines == []
    end

    test "multiple template routines sorted by position" do
      r1 = make_routine(%{name: "Evening", position: 1, tasks: []})
      r0 = make_routine(%{name: "Morning", position: 0, tasks: []})
      day = make_day(%{schedule: %{routines: [r1, r0]}})

      rd = Scheduling.resolve_day(day)
      names = Enum.map(rd.routines, & &1.name)
      assert names == ["Morning", "Evening"]
    end

    test "Core Habits template routine excluded from resolved_routines" do
      core = make_routine(%{name: "Core Habits", kind: :core_habits, position: 0, tasks: [make_task(%{text: "Run", order_key: "0001"})]})
      morning = make_routine(%{name: "Morning", position: 1, tasks: []})
      day = make_day(%{schedule: %{routines: [core, morning]}})

      rd = Scheduling.resolve_day(day)
      names = Enum.map(rd.routines, & &1.name)
      refute "Core Habits" in names
      assert "Morning" in names
    end
  end

  # ── resolve_week/1 ────────────────────────────────────────────────────────────

  describe "resolve_week/1" do
    test "returns a ResolvedWeek struct" do
      week = make_week([make_day(%{})])
      assert %ResolvedWeek{} = Scheduling.resolve_week(week)
    end

    test "days sorted by date regardless of input order" do
      d_wed = make_day(%{date: ~D[2026-03-11]})
      d_mon = make_day(%{date: ~D[2026-03-09]})
      d_fri = make_day(%{date: ~D[2026-03-13]})
      week = make_week([d_wed, d_fri, d_mon])

      rw = Scheduling.resolve_week(week)
      dates = Enum.map(rw.days, & &1.day.date)
      assert dates == [~D[2026-03-09], ~D[2026-03-11], ~D[2026-03-13]]
    end

    test "days sorted correctly across a month boundary (regression: day-of-month must not precede month)" do
      # March 30 (day=30) must come before April 1 (day=1).
      # Sorting %Date{} structs directly uses map term order (:day before :month),
      # which incorrectly puts April 1 first. Date.to_erl/1 fixes this.
      d_mon = make_day(%{date: ~D[2026-03-30]})
      d_tue = make_day(%{date: ~D[2026-03-31]})
      d_wed = make_day(%{date: ~D[2026-04-01]})
      week = make_week([d_wed, d_mon, d_tue])

      rw = Scheduling.resolve_week(week)
      dates = Enum.map(rw.days, & &1.day.date)
      assert dates == [~D[2026-03-30], ~D[2026-03-31], ~D[2026-04-01]]
    end

    test "week_slots sorted by position" do
      s2 = struct(Container, %{id: nil, kind: "week_slot", slot_track: %SlotTrack{name: "movies"}, slot_track_id: 2, position: 2, tasks: []})
      s1 = struct(Container, %{id: nil, kind: "week_slot", slot_track: %SlotTrack{name: "albums"}, slot_track_id: 1, position: 1, tasks: []})
      week = make_week([make_day(%{})], week_slot_containers: [s2, s1])

      rw = Scheduling.resolve_week(week)
      types = Enum.map(rw.week_slots, & &1.slot_track.name)
      assert types == ["albums", "movies"]
    end

    test "core_habits extracted from first day's Core Habits routine" do
      habit = make_task(%{text: "Meditate", order_key: "0001"})
      core_routine = make_routine(%{name: "Core Habits", kind: :core_habits, position: 1, tasks: [habit]})
      other_routine = make_routine(%{name: "Morning", position: 2, tasks: []})

      d1 = make_day(%{date: ~D[2026-03-09],
        schedule: %{routines: [core_routine, other_routine]}})
      d2 = make_day(%{date: ~D[2026-03-10]})

      week = make_week([d1, d2])
      rw = Scheduling.resolve_week(week)

      assert length(rw.core_habits) == 1
      assert hd(rw.core_habits).text == "Meditate"
    end

    test "core_habits extracted from first day after date sort" do
      # d2 has earlier date — should be first after sort
      habit = make_task(%{text: "Run", order_key: "0001"})
      core_routine = make_routine(%{name: "Core Habits", kind: :core_habits, position: 1, tasks: [habit]})
      d_later = make_day(%{date: ~D[2026-03-10], schedule: %{routines: []}})
      d_first = make_day(%{date: ~D[2026-03-09],
        schedule: %{routines: [core_routine]}})

      # Pass in reverse order — d_later first
      week = make_week([d_later, d_first])
      rw = Scheduling.resolve_week(week)

      # Core habits should come from the date-sorted first day (d_first)
      assert length(rw.core_habits) == 1
      assert hd(rw.core_habits).text == "Run"
    end

    test "empty week → empty days, week_slots, core_habits" do
      week = make_week([])
      rw = Scheduling.resolve_week(week)
      assert rw.days == []
      assert rw.week_slots == []
      assert rw.core_habits == []
    end
  end
end
