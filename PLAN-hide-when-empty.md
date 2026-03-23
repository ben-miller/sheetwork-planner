# Plan: always-inline insert + hide_when_empty

## Goal

Support YAML like:

```yaml
- text: Kichijoji
  hide_when_empty: true
  items:
    - insert: kichijoji_am
      important: true
    - insert: kichijoji_pm
```

**PDF**: tasks from `kichijoji_am`/`kichijoji_pm` appear inline — no "Kichijoji" header.
**UI planner**: slot shows via DroppableSlot with its normal label from slot registry.
**hide_when_empty**: when all nested insertions are empty, the item is dropped entirely (from both PDF and planner resolved routines).

## Behavior

`insert:` is always inline — no display_name wrapper, ever.

For `:item` tasks in the template routine:
- `hide_when_empty: false` (default): keep item with expanded children (unchanged behavior)
- `hide_when_empty: true`, children expand to empty → drop item (`[]`)
- `hide_when_empty: true`, children non-empty → keep parent item with expanded children (parent label shows in PDF)

`important: true` on an `insert:` line propagates to all tasks from that slot.

## Files

1. `priv/repo/migrations/TIMESTAMP_add_hide_when_empty_to_tasks.exs` — new
2. `lib/sheetwork/schema/task.ex` — add `hide_when_empty` field
3. `lib/sheetwork/importer.ex` — parse + persist `hide_when_empty`
4. `lib/sheetwork/scheduling.ex`
   - `:slot` expand_slot_task: remove display_name wrapper, always inline
   - New `:item` expand_slot_task clause: recurse + hide_when_empty logic
   - Remove `slot_track_display_name/1` (unused)
5. `lib/sheetwork/template_routines/yaml_codec.ex` — add hide_when_empty to item_flags
6. `lib/sheetwork/template_routines/snapshots.ex` — serialize/deserialize hide_when_empty

## Tests

- Update: "display_name wraps items under parent" → now always inline
- Add: nested slot inside item children expands inline
- Add: hide_when_empty: true hides parent when slot empty
- Add: hide_when_empty: true inlines children when slot non-empty (no parent in output)
- Add: hide_when_empty: false (default) keeps parent with expanded children
- Add: yaml_codec round-trip for hide_when_empty: true and false
