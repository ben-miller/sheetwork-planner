defmodule Sheetwork.TemplateRoutines.YamlCodecTest do
  use ExUnit.Case, async: true

  alias Sheetwork.TemplateRoutines.YamlCodec
  alias Sheetwork.Schema.Task

  # ── serialize ────────────────────────────────────────────────────────────────

  describe "serialize/1 — routine" do
    test "minimal routine (no tags, no items)" do
      task = %Task{kind: :routine, text: "Morning", only_tags: [], except_tags: [], children: []}
      yaml = YamlCodec.serialize(task)
      assert yaml =~ "routine: Morning"
    end

    test "routine with only_tags" do
      task = %Task{kind: :routine, text: "Morning", only_tags: ["weekday"], except_tags: [], children: []}
      yaml = YamlCodec.serialize(task)
      assert yaml =~ "only: [weekday]"
      refute yaml =~ "except:"
    end

    test "routine with except_tags" do
      task = %Task{kind: :routine, text: "Evening", only_tags: [], except_tags: ["night-out"], children: []}
      yaml = YamlCodec.serialize(task)
      assert yaml =~ "except: [night-out]"
      refute yaml =~ "only:"
    end

    test "routine with plain string items" do
      child = %Task{kind: :item, text: "Wake up", order_key: "000001", important: false, only_tags: [], except_tags: [], children: []}
      task = %Task{kind: :routine, text: "Morning", only_tags: [], except_tags: [], children: [child]}
      yaml = YamlCodec.serialize(task)
      assert yaml =~ "items:"
      assert yaml =~ "- Wake up"
    end

    test "routine with important item" do
      child = %Task{kind: :item, text: "Class", order_key: "000001", important: true, only_tags: [], except_tags: [], children: []}
      task = %Task{kind: :routine, text: "Morning", only_tags: [], except_tags: [], children: [child]}
      yaml = YamlCodec.serialize(task)
      assert yaml =~ "text: Class"
      assert yaml =~ "important: true"
    end

    test "routine with slot" do
      child = %Task{kind: :slot, slot_name: "errands", order_key: "000001", important: false, only_tags: [], except_tags: [], children: []}
      task = %Task{kind: :routine, text: "Morning", only_tags: [], except_tags: [], children: [child]}
      yaml = YamlCodec.serialize(task)
      assert yaml =~ "- insert: errands"
    end

    test "routine with important slot" do
      child = %Task{kind: :slot, slot_name: "at_school", order_key: "000001", important: true, only_tags: [], except_tags: [], children: []}
      task = %Task{kind: :routine, text: "Morning", only_tags: [], except_tags: [], children: [child]}
      yaml = YamlCodec.serialize(task)
      assert yaml =~ "insert: at_school"
      assert yaml =~ "important: true"
    end

    test "routine with nested sub-items" do
      grandchild1 = %Task{kind: :item, text: "Process notes", order_key: "000001", important: false, only_tags: [], except_tags: [], children: []}
      grandchild2 = %Task{kind: :slot, slot_name: "at_school", order_key: "000002", important: false, only_tags: [], except_tags: [], children: []}
      child = %Task{kind: :item, text: "Class", order_key: "000001", important: true, only_tags: [], except_tags: [], children: [grandchild1, grandchild2]}
      task = %Task{kind: :routine, text: "Morning", only_tags: [], except_tags: [], children: [child]}
      yaml = YamlCodec.serialize(task)
      assert yaml =~ "text: Class"
      assert yaml =~ "Process notes"
      assert yaml =~ "at_school"
    end

    test "routine with anonymous separator" do
      child = %Task{kind: :separator, text: nil, order_key: "000001", only_tags: [], except_tags: [], children: []}
      task = %Task{kind: :routine, text: "Morning", only_tags: [], except_tags: [], children: [child]}
      yaml = YamlCodec.serialize(task)
      assert yaml =~ "---"
    end

    test "routine with :hint child serializes as plain item (legacy hint inside routine)" do
      child = %Task{kind: :hint, text: "Stay focused", order_key: "000001", only_tags: [], except_tags: [], children: []}
      task = %Task{kind: :routine, text: "Morning", only_tags: [], except_tags: [], children: [child]}
      yaml = YamlCodec.serialize(task)
      assert yaml =~ "- Stay focused"
    end
  end

  describe "serialize/1 — hint_block" do
    test "minimal hint_block" do
      task = %Task{kind: :hint_block, text: "Tips", only_tags: [], except_tags: [], children: []}
      yaml = YamlCodec.serialize(task)
      assert yaml =~ "hint_block: Tips"
      assert yaml =~ "hints:"
    end

    test "hint_block with separator child task" do
      sep = %Task{kind: :separator, text: "After school", order_key: "000000", only_tags: [], except_tags: [], children: []}
      task = %Task{kind: :hint_block, text: "Tips", only_tags: [], except_tags: [], children: [sep]}
      yaml = YamlCodec.serialize(task)
      assert yaml =~ "separator: After school"
    end

    test "hint_block with hints" do
      child = %Task{kind: :hint, text: "Study hard", order_key: "000001", only_tags: [], except_tags: [], children: []}
      task = %Task{kind: :hint_block, text: "Tips", only_tags: [], except_tags: [], children: [child]}
      yaml = YamlCodec.serialize(task)
      assert yaml =~ "- Study hard"
    end

    test "hint with only_tags is serialized as map" do
      child = %Task{kind: :hint, text: "Rest", order_key: "000001", only_tags: ["tired"], except_tags: [], children: []}
      task = %Task{kind: :hint_block, text: "Tips", only_tags: [], except_tags: [], children: [child]}
      yaml = YamlCodec.serialize(task)
      assert yaml =~ "text: Rest"
      assert yaml =~ "only: [tired]"
    end
  end

  # ── parse ─────────────────────────────────────────────────────────────────────

  describe "parse/1" do
    test "parses valid routine YAML" do
      yaml = "routine: Morning\nonly: [weekday]\nitems:\n  - Wake up\n"
      assert {:ok, map} = YamlCodec.parse(yaml)
      assert map["routine"] == "Morning"
      assert map["only"] == ["weekday"]
      assert map["items"] == ["Wake up"]
    end

    test "parses valid hint_block YAML" do
      yaml = "hint_block: Tips\nhints:\n  - Study hard\n"
      assert {:ok, map} = YamlCodec.parse(yaml)
      assert map["hint_block"] == "Tips"
    end

    test "returns error for non-map YAML (list)" do
      assert {:error, _} = YamlCodec.parse("- item1\n- item2\n")
    end
  end

  # ── round-trip ────────────────────────────────────────────────────────────────

  describe "round-trip" do
    test "routine serializes and re-parses to equivalent map" do
      child = %Task{kind: :item, text: "Wake up", order_key: "000001", important: false, only_tags: [], except_tags: [], children: []}
      task = %Task{kind: :routine, text: "Morning", only_tags: ["weekday"], except_tags: [], children: [child]}

      yaml = YamlCodec.serialize(task)
      assert {:ok, map} = YamlCodec.parse(yaml)
      assert map["routine"] == "Morning"
      assert map["only"] == ["weekday"]
      assert hd(map["items"]) == "Wake up"
    end

    test "hint_block round-trip preserves name, separator, and hints" do
      sep = %Task{kind: :separator, text: "After school", order_key: "000000", only_tags: [], except_tags: [], children: []}
      child = %Task{kind: :hint, text: "Study hard", order_key: "000001", only_tags: [], except_tags: [], children: []}
      task = %Task{kind: :hint_block, text: "Tips", only_tags: ["class"], except_tags: [], children: [sep, child]}

      yaml = YamlCodec.serialize(task)
      assert {:ok, map} = YamlCodec.parse(yaml)
      assert map["hint_block"] == "Tips"
      assert map["separator"] == "After school"
      assert hd(map["hints"]) == "Study hard"
    end

    test "routine with important item round-trips" do
      child = %Task{kind: :item, text: "Class", order_key: "000001", important: true, only_tags: [], except_tags: [], children: []}
      task = %Task{kind: :routine, text: "Morning", only_tags: [], except_tags: [], children: [child]}

      yaml = YamlCodec.serialize(task)
      {:ok, map} = YamlCodec.parse(yaml)
      item = hd(map["items"])
      assert is_map(item)
      assert item["text"] == "Class"
      assert item["important"] == true
    end

    test "routine with slot round-trips" do
      child = %Task{kind: :slot, slot_name: "errands", order_key: "000001", important: false, only_tags: [], except_tags: [], children: []}
      task = %Task{kind: :routine, text: "Daily", only_tags: [], except_tags: [], children: [child]}

      yaml = YamlCodec.serialize(task)
      {:ok, map} = YamlCodec.parse(yaml)
      item = hd(map["items"])
      assert is_map(item)
      assert item["insert"] == "errands"
    end

    test "item with hide_when_empty: true round-trips" do
      slot = %Task{kind: :slot, slot_name: "kichijoji_am", order_key: "000001", important: true, only_tags: [], except_tags: [], children: []}
      child = %Task{kind: :item, text: "Kichijoji", order_key: "000001", hide_when_empty: true,
                    important: false, only_tags: [], except_tags: [], children: [slot]}
      task = %Task{kind: :routine, text: "Go Out", only_tags: [], except_tags: [], children: [child]}

      yaml = YamlCodec.serialize(task)
      assert yaml =~ "hide_when_empty: true"
      {:ok, map} = YamlCodec.parse(yaml)
      item = hd(map["items"])
      assert item["text"] == "Kichijoji"
      assert item["hide_when_empty"] == true
      assert hd(item["items"])["insert"] == "kichijoji_am"
      assert hd(item["items"])["important"] == true
    end

    test "item with hide_when_empty: false omits the flag" do
      child = %Task{kind: :item, text: "Simple", order_key: "000001", hide_when_empty: false,
                    important: false, only_tags: [], except_tags: [], children: []}
      task = %Task{kind: :routine, text: "Daily", only_tags: [], except_tags: [], children: [child]}

      yaml = YamlCodec.serialize(task)
      refute yaml =~ "hide_when_empty"
    end

    test "routine with highlight: true serializes the flag and round-trips" do
      task = %Task{kind: :routine, text: "Morning Zen", only_tags: ["morning-zen"], except_tags: [],
                   highlight: true, important: false, children: []}

      yaml = YamlCodec.serialize(task)
      assert yaml =~ "highlight: true"
      {:ok, map} = YamlCodec.parse(yaml)
      assert map["highlight"] == true
    end

    test "routine with highlight: false omits the flag" do
      task = %Task{kind: :routine, text: "Daily", only_tags: [], except_tags: [],
                   highlight: false, important: false, children: []}

      yaml = YamlCodec.serialize(task)
      refute yaml =~ "highlight"
    end
  end
end
