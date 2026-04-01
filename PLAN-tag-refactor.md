# Plan: Tag Refactor

## Goal

Introduce three clearly separated tag concepts:

| Concept | Table | Description |
|---|---|---|
| **context-tags** | `context_tags` | User-defined semantic tags used in routine `only:`/`except:` filters |
| **day-tags** | `day_tag_registry` | Named day-scoped tags (e.g. `open-day`), admin-managed registry |
| **behavioral flags** | columns on `days` | Mutually exclusive layout mode + agenda flag |

Day-of-week tags (`mon`–`sun`, `weekday`, `weekend`) are dropped from the DB entirely — always derivable from `day_of_week`.

---

## Phase 1 — Rename tags → context_tags

### Migrations
- Rename `tags` → `context_tags`
- Rename `day_tags` join → `day_context_tags` (column `tag_id` → `context_tag_id`)

### Schema / code
- `Tag` → `ContextTag` (`lib/sheetwork/schema/context_tag.ex`)
- Update all aliases, queries, preloads across:
  - `week_factory.ex`
  - `week_serializer.ex`
  - `scheduling.ex`
  - `config_controller.ex`
  - `tag_live.ex` (admin)
  - `day_live.ex` (admin)
  - `week_inspect_live.ex`
- Frontend: `fetchAllTags()` stays, endpoint unchanged (`GET /api/tags` can stay or be renamed later)

---

## Phase 2 — Behavioral flags on `days`

### Migrations
- Add `layout` (string, nullable) to `days` — values: `"pinned"` | `"crammed"` | `nil`
- Add `exclude_agenda` (boolean, default `false`) to `days`
- Delete rows from `context_tags` where `name IN ('layout-pinned', 'layout-crammed', 'exclude-agenda')` (cascades `day_context_tags` join rows)
- Delete rows from `default_day_tags` where `tag_name IN ('layout-pinned', 'layout-crammed', 'exclude-agenda')`

### Schema
- Add `layout` and `exclude_agenda` fields to `Day` schema
- Add to `Day.changeset/2` cast

### Backend logic
- `builder.ex`: replace `MapSet.member?(rd.tag_set, "layout-pinned")` etc. with direct `day.layout == "pinned"` / `day.exclude_agenda` reads. The `rd.tag_set` is no longer involved for behavioral flags.
- `week_serializer.ex`: serialize `layout` and `exclude_agenda` onto the day JSON
- `WeekFactory`: stop inserting behavioral tag rows; read `default_layout` app setting (Phase 3) to set `layout` on new days

### Frontend
- `types/index.ts`: add `layout: "pinned" | "crammed" | null` and `exclude_agenda: boolean` to `Day`; remove `day_offers` reference if any remain
- `buildCols.ts`: `hasLayoutPinned` reads `day.layout === "pinned"` instead of tag check
- `WeekDayColumn.tsx`: behavioral flag display reads from new fields

---

## Phase 3 — Day-tags registry

### Migrations
- Create `day_tag_registry` table: `id`, `name` (unique), `inserted_at`, `updated_at`
- Create `day_day_tags` join table: `day_id`, `day_tag_registry_id` (composite PK)
- Migrate `open-day`: insert into `day_tag_registry`; copy `day_context_tags` rows for `open-day` into `day_day_tags`; delete `open-day` from `context_tags` (cascades join rows)

### Schema
- New `DayTagRegistry` schema (`lib/sheetwork/schema/day_tag_registry.ex`)
- Add `many_to_many :day_tags, DayTagRegistry, join_through: "day_day_tags"` to `Day`

### Backend logic
- `scheduling.ex`: preload `day.day_tags`; include day-tag names in `day_tag_set` union (alongside context-tags and derived day-of-week tags). Routines using `only: [open-day]` continue to work.
- `week_serializer.ex`: serialize `day_tags` names onto day JSON
- `config_controller.ex`: add CRUD endpoints for day-tag registry
- `WeekFactory`: `default_day_tags` table now seeds day-tags (not context-tags). Update `persist_day` to look up registry rows and insert into `day_day_tags` join.
- `DefaultDayTag` schema: `tag_name` now references day-tag registry names

### Admin UI
- New `DayTagRegistryLive` Backpex resource: name field, list view, create/delete
- Add to admin sidebar and router

### Frontend
- `types/index.ts`: add `day_tags: string[]` to `Day`
- `DayTagsModal`: add a TagPicker for day-tags (separate from context-tags Applies picker); options from a new `fetchDayTags()` API call
- `api/config.ts`: add `fetchDayTags()` → `GET /api/day-tags`
- Pages that open `DayTagsModal` (`AgendaPage`, `TemplatePage`, `WeekColumnsPage`): fetch day-tags list, pass to modal; handle `update_day_tags` channel message to include day-tags

---

## Phase 4 — Drop day-of-week tags from DB

### Migrations
- Delete rows from `context_tags` where `name IN ('mon','tue','wed','thu','fri','sat','sun','weekday','weekend')` — cascades `day_context_tags` rows
- These names are derived from `day_of_week` at runtime; no join rows needed

### Backend logic
- `WeekFactory`: stop calling `upsert_tags` for day-of-week names; stop inserting them into `day_context_tags`
- `scheduling.ex`: day-of-week tags are already added to `tag_set` via `Day.tags` preload today; after this phase they come purely from `IMPLICIT_DAY_TAGS`-equivalent logic in Elixir (derive from `day.day_of_week`)
- `doc/tags.ex` `compute_day_tags`: already derives auto-tags from date — confirm no DB read for these

---

## Phase 5 — Default layout app setting + admin UI

### Backend
- `WeekFactory`: read `app_settings` key `default_layout` (`"pinned"` | `"crammed"` | `nil`); set `days.layout` accordingly on new day creation

### Admin UI (frontend)
- `AdminPage.tsx`: add a "Default Layout" control (select: Flow / Pinned / Crammed) in the settings section
- Reads/writes `app_settings.default_layout` via existing `GET/PUT /api/app-settings`

---

## Execution order

1. Phase 1 (rename) — purely mechanical, low risk, unblocks clean naming everywhere
2. Phase 2 (behavioral flags) — removes behavioral tags from the tag system
3. Phase 4 (drop day-of-week tags) — clean up now that context_tags is settled
4. Phase 3 (day-tags registry) — new concept, builds on clean foundation
5. Phase 5 (default layout setting) — small addition once Phase 2 is done

Phases 2 and 4 can be done together in one migration pass since both only touch `context_tags`.

---

## Files touched (summary)

**Migrations** (6–7 new files)

**Elixir**
- `lib/sheetwork/schema/tag.ex` → rename to `context_tag.ex`
- `lib/sheetwork/schema/day.ex`
- `lib/sheetwork/schema/day_tag_registry.ex` (new)
- `lib/sheetwork/week_factory.ex`
- `lib/sheetwork/scheduling.ex`
- `lib/sheetwork/doc/builder.ex`
- `lib/sheetwork_web/week_serializer.ex`
- `lib/sheetwork_web/controllers/api/config_controller.ex`
- `lib/sheetwork_web/live/admin/tag_live.ex`
- `lib/sheetwork_web/live/admin/day_live.ex`
- `lib/sheetwork_web/live/admin/day_tag_registry_live.ex` (new)
- `lib/sheetwork_web/router.ex`

**TypeScript**
- `assets/src/types/index.ts`
- `assets/src/api/config.ts`
- `assets/src/lib/buildCols.ts`
- `assets/src/components/DayTagsModal.tsx`
- `assets/src/components/WeekDayColumn.tsx`
- `assets/src/pages/AdminPage.tsx`
- `assets/src/pages/WeekColumnsPage.tsx`
- `assets/src/pages/AgendaPage.tsx`
- `assets/src/pages/TemplatePage.tsx`
