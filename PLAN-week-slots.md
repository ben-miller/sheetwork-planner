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

## Phase 1.5 — Suggestions dict + scheduled counting (2026-03-02, COMPLETE)

### YAML model changes
- `movies`/`albums` moved into a `suggestions:` dict in weekly instance files:
  `suggestions.movies`, `suggestions.albums` (scope: `week-suggestions`)
- Targeted slots (`dance_events`, `social_plans`, `avoidance_tasks`, etc.) no longer
  populated as top-level week-level lists; items exist only as day insertion items
  tagged with the slot's implicit tags

### Importer changes
- `build_week_slots/1`: `week-suggestions` slots now read from `data["suggestions"][slot_type]`
  instead of `data[slot_type]`; plain `week` slots unchanged

### Admin UI changes
- New `compute_scheduled_counts/2`: counts insertion items across all days whose
  semantic tags intersect a slot type's `tags` list
- `week_slots_panel`: computes scheduled counts, threads through `slot_card` → `slot_badge`
- `slot_badge`: uses `scheduled_counts` instead of `length(slot.items)` for badge count
- `targeted` filter: uses `scheduled_counts` instead of `slot.items == []` for hide logic

## Remaining phases
- Phase 2: "Weekly Planning" agenda page in Typst PDF
- Phase 3: Inbox + task movement web UI
- Phase 4: Quarterly planning — reads from `<quarter>.yml` (same key format as current
  week-level slot lists) to populate a "Quarterly Planning" page
- Phase 5: Refactor (rename ChecklistItem → Task, etc.)
