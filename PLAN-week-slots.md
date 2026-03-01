# Plan: Weekly Planning Slots & Task Tags — Phase 1

Status: **COMPLETE** (2026-03-01)

## What was implemented

### Schema changes (migration `20260301000001_add_week_slots`)
- `checklist_items`: added `tags` (`{:array, :map}`, JSONB[], default `[]`) and `short_name` (string, nullable)
- New table `week_slots`: `week_id` FK, `slot_type`, `position`
- New table `week_slot_items`: `week_slot_id` FK, `position`, `text`, `short_name`, `tags`

### New Ecto schemas
- `lib/sheetwork/schema/week_slot.ex` — `WeekSlot` (belongs_to Week, has_many items)
- `lib/sheetwork/schema/week_slot_item.ex` — `WeekSlotItem` (belongs_to WeekSlot)

### Updated schemas
- `Week`: `has_many :week_slots, WeekSlot`
- `ChecklistItem`: `field :tags, {:array, :map}, default: []` and `field :short_name, :string`

### YAML template changes (`worksheets/templates/weekly.yml`)
- Added `slot_types:` registry covering all week-scoped and day-scoped slots
- Week-scoped: movies, albums, dance_events, social_plans, tiny_trips, shopping_trips, looking_for, gifts, avoidance_tasks, market_tests, inbox
- Day-scoped: morning_tasks, in_shibuya, before_commute, after_commute, evening_tasks, outings, night-out
- Metadata per slot: `label`, `scope`, `tags` (implicit), `target` or `suggested`

### Importer changes (`lib/sheetwork/importer.ex`)
- `extract_template_config/1`: stores `slot_types` in `week.config["slot_types"]`
- New `build_week_slots/1`: filters week-scoped slot_types, creates `%WeekSlot{}` + `%WeekSlotItem{}` for each populated top-level YAML key
- `build_week_slot/3`: parses string and map items; supports `text:`, `short:`, `tags:` keys
- `parse_semantic_tags/1`: converts `["movie", "dance-practice"]` → `[%{"name" => "movie"}, ...]`
- Insertion items now support `tags:` and `short:` keys → `ChecklistItem.tags` and `short_name`
- `persist_week/1`: added `:week_slots` step in the Ecto.Multi transaction
- All `persist_*` functions updated to include `tags` and `short_name`

### Doc.Builder changes (`lib/sheetwork/doc/builder.ex`)
- `from_week/1` (DB path): preloads `week_slots: :items`
- `ensure_preloaded/1`: same
- `resolve_from_week/1`: calls `resolve_week_slots/1`, adds `"week_slots"` to output map
- New `resolve_week_slots/1`: converts `%WeekSlot{}` list to JSON-serializable maps

### Admin UI changes (`lib/sheetwork_web/live/admin/week_inspect_live.ex`)
- `load_week/1`: preloads `week_slots: :items`
- New `week_slots_panel/1` component: grid showing all week slots with items
  - `slot_badge/1`: shows target fulfillment (green ✓ / yellow count/n) or suggested count
  - Slot labels from `slot_types` config or auto-generated from snake_case name
  - Item tags shown as badges; short_name in parens when present

## Remaining phases
- Phase 2: "Weekly Planning" agenda page in Typst PDF
- Phase 3: Inbox + task movement web UI
- Phase 4: Quarterly planning
- Phase 5: Refactor (rename ChecklistItem → Task, etc.)
