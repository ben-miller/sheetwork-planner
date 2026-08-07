# Sheetwork Architecture

## Overview

Sheetwork is an Elixir/Phoenix application that generates printable worksheet PDFs.
Business logic (scheduling resolution, tag filtering, slot expansion) lives entirely
in Elixir. A Rust NIF handles the final Typst compilation step.

## Stack

| Layer | Technology | Role |
|-------|-----------|------|
| Web UI | Phoenix (LiveView + React) | Worksheet preview, planner, template editor, admin |
| Scheduling | Elixir (`Sheetwork.Scheduling`) | Tag filtering, slot expansion, ordering |
| PDF assembly | Elixir (`Doc.Builder`) | Resolves `%Week{}` → Typst-format map |
| PDF rendering | Rust NIF (Rustler) | JSON → Typst source → PDF bytes |
| Database | PostgreSQL + Ecto | Weeks, days, routines, tasks, insertions, slots |

## High-Level Flow

```
DB (Repo.preload) ──────────────► Doc.Builder.from_week/1
                                           │
                                  Scheduling.resolve_week(%Week{})
                                           │
                                  %ResolvedWeek{days, week_slots, ...}
                                           │
                                  build Typst-format map
                                           │
                                  %Doc{template: "weekly", data: map}
                                           │
                                  Pdf.render(doc) → PDF bytes
```

## Module Map

### Core pipeline

| Module | Purpose |
|--------|---------|
| `Sheetwork.Scheduling` | Pure scheduling resolution: tag filtering, slot expansion, ordering |
| `Sheetwork.Doc.Builder` | Converts `%Week{}` → Typst-format map via `Scheduling` |
| `Sheetwork.Doc` | `%Doc{}` struct + `to_json/1` serialization |
| `Sheetwork.Pdf` | Rustler NIF — `render(doc)` → PDF bytes |
| `Sheetwork.PdfWorker` | GenServer: serializes renders, in-memory PDF cache, PubSub invalidation |

### Routine template

| Module | Purpose |
|--------|---------|
| `Sheetwork.TemplateRoutines` | Loads routines from the `routine_template` DB record |
| `Sheetwork.TemplateRoutines.Snapshots` | Snapshots the template on every mutation; serves frozen snapshots for past/today rendering |
| `Sheetwork.TaskMover` | Drag-and-drop reordering via two-phase `order_key` rewrite |

### Web layer

| Module | Purpose |
|--------|---------|
| `SheetworkWeb.PdfController` | Serves rendered PDFs |
| `SheetworkWeb.WorksheetLive` | Full-screen iframe preview with live reload |
| `SheetworkWeb.WeekSerializer` | Week → JSON for PlannerChannel / WeekController |
| `SheetworkWeb.PlannerChannel` | Phoenix Channel for the weekly planner UI |
| `SheetworkWeb.Api.TemplateRoutineController` | REST API for template CRUD and reposition |

### Support

| Module | Purpose |
|--------|---------|
| `Sheetwork.FileWatcher` | Watches `lib/`; broadcasts `"worksheets:changed"` on PubSub |
| `Sheetwork.Importer` | Imports YAML week files into the DB (weeks, days, insertions, slots) |

## Data Model

Weekly data is stored across several tables. The key design is a unified `tasks`
table and a `containers` join table:

```
routine_template ──owns──► container ◄──── tasks  (routines + their items)
insertions       ──owns──►     "    ◄──── tasks  (day's scheduled items)
week_slots       ──owns──►     "    ◄──── tasks  (movies, albums, etc.)
```

**`containers`** — single FK target so tasks don't need separate nullable FKs per
container type. Each container is owned by exactly one source entity.

**`tasks`** — unified table for all item types. Fields:
- `kind`: `:item`, `:hint`, `:separator`, `:slot`, `:routine`, `:hint_block`, `:spacer`, `:delimiter`, `:core_habits`
- `order_key`: zero-padded decimal string for lexicographic ordering
- `parent_id`: nullable self-reference for nested items
- `slot_name`: for `:slot` tasks — names the insertion to expand at render time
- `only_tags` / `except_tags`: day-tag filtering constraints
- `only_insert`: show only when the named insertion slot is non-empty
- Flags: `important`, `appointment`, `core_task`, `highlight`, `hide_when_empty`

**`routine_template`** — a single record per user whose container holds root `Task`
rows (each is a routine, `kind: :routine` or `:hint_block`) with nested children
(the checklist items). This is **the weekly structure** — it defines which routines
and slot insertions appear in every day's planner view.

Two places in the UI expose the weekly structure:
- **Admin Settings → Structure panel** (`AdminPage` → `RoutineStructureList`): flat
  list of routine cards, drag-to-reorder, click to open the YAML editor.
- **Structure tab** (`/planner/week/:date/template`, `TemplatePage`): same data, full-page view.

Both call `GET /api/template` (`TemplateRoutineController.index`). If that endpoint
crashes (e.g. a bad task kind in the template), both views silently appear empty.

**Routine kinds and valid children:**

| Root kind | YAML key | Valid children |
|-----------|----------|----------------|
| `:routine` | `routine:` | `:item`, `:slot`, `:separator`, `:spacer` |
| `:hint_block` | `hint_block:` | `:hint`, `:separator` (one, as the divider) |
| `:core_habits` | `core_habits:` | `:item` |

`:hint` tasks are **only valid inside a `hint_block`**. Placing a `:hint` child
inside a regular `:routine` is a data error — `YamlCodec.serialize` will render
it as a plain text item (graceful fallback) but it should not be created that way
in seeds or migrations.

**`routine_template_snapshots`** — one row per date (`valid_from`). On every
template mutation, a snapshot is upserted for **tomorrow** (not today). This means:
- Today's column uses the most recent snapshot with `valid_from <= today`, which
  reflects the template state before any of today's changes (frozen).
- Template mutations take effect starting tomorrow.
- `Snapshots.load_for_date/2` (`user_id, date`) finds the most recent applicable snapshot.

**`week_slots`** — `slot_type`, `position`; tasks are the slot's items (movies, albums, etc.).

**`insertions`** — `name`, `display_name`, `day_id`; tasks are the day's scheduled items.

## Scheduling Resolution

`Sheetwork.Scheduling` is a pure module (no Repo, no Ecto.Query). It takes
already-loaded structs and returns `%ResolvedWeek{}` / `%ResolvedDay{}`.

Key operations in `resolve_day/2`:
1. Build `day_tag_set` from `day.context_tags` + implicit day-of-week tags (derived from `day.day_of_week`)
2. **Sort routines by position** — fixes ordering bug when building PDFs
3. Filter routines: reject "Core Habits", apply tag constraints
4. For each routine: filter tasks by `only_tags`/`except_tags` and `only_insert`, then
   expand `:slot` tasks into the corresponding insertion's tasks
5. Pre-compute `agenda_items` and `slot_order` from the pre-expansion task list
6. Filter `reflection_prompts` by day tags

`resolve_week/1` additionally:
- **Sorts days by date** — fixes column ordering bug in PDFs
- Sorts `week_slots` by position
- Extracts `core_habits` from the first (date-sorted) day's "Core Habits" routine

## Scheduling Constraints & Planner Data Flow

### Task constraint fields

Tasks carry several fields that drive planner drag-and-drop and sidebar scheduling:

| Field | Type | Purpose |
|-------|------|---------|
| `requires` | `string \| nil` | Boolean expression; must be satisfied by target slot's `offers` for a drop to be allowed. |
| `satisfies` | `string[]` | Names of `SchedulingTarget` slots this task counts toward (sidebar scheduling counts). |
| `applies` | `string[]` | Tags this task injects into the day's effective tag set when present in an insertion or day_tags container. Used to derive implicit day state (e.g. "in-kichijoji" applied by a location task). |
| `prefers` | `string[]` | Soft-preference slot names; drives drag highlight but not enforcement. |

`offers` lives on **`SlotTrack`**, not on tasks. It declares what a slot provides to
tasks that `requires` something. Special value `"*"` in `offers` satisfies any
`requires` expression unconditionally.

### `requires` expression grammar

Evaluated in `assets/src/lib/requiresExpr.ts` (`evaluateRequires(expr, offers)`).
Pure frontend — no backend evaluation.

```
expr := or
or   := and ('OR' and)*
and  := not ('AND' not)*
not  := 'NOT' atom | atom
atom := '(' expr ')' | tag
```

Tags are `[a-z0-9-]+` matched against the slot's `offers` array (case-sensitive).
`AND`/`OR`/`NOT` keywords are case-insensitive. `"*"` in `offers` short-circuits
the whole expression to `true`.

`tryEvaluateRequires` is the permissive wrapper — returns `true` on parse error
(permissive by design so typos don't break the UI).

Evaluated in three places:
- **During drag** (`WeekColumnsPage.tsx`): every visible slot gets `isHighlighted` /
  `isExcluded` recomputed as the dragged item moves.
- **`onDragOver` / `onDragEnd`**: gates whether a cross-slot move is committed.
- **Item render**: `error` prop on `SortableTaskItem` flags a misplaced item
  (item is already in a slot that doesn't satisfy its `requires`).

### Orphan slots

When a slot is removed from the template entirely (not just tag-filtered), it drops
out of `full_slot_order`. Any tasks already in that day's insertion container would
become invisible without special handling.

`buildCols` (`assets/src/lib/buildCols.ts`) handles this with an extra pass after
building `orderedSlots`: any insertion container that has tasks but whose name is
absent from `full_slot_order` is appended as an **orphan slot** with `hidden: true`.
Hidden slots render with a red label (same styling as tag-gated slots), making the
orphaned tasks visible so they can be moved or deleted.

The insertion container and its tasks are never deleted when a template slot is
removed - only the template task record is affected. The data remains intact.

### `slot_registry` data flow

```
slot_tracks table (DB)
  └─ WeekSerializer.week_json/2         (lib/sheetwork_web/week_serializer.ex)
       SELECT * FROM slot_tracks
       → slot_registry = %{name => %{label, scope, offers}}
       → embedded in week JSON as week.slot_registry
  └─ Frontend: week.slot_registry       (Week type, assets/src/types/index.ts)
       → buildCols(week, nextWeek, week.slot_registry)
         runs on every `week_updated` push   (WeekColumnsPage.tsx)
  └─ Per day-scoped slot:
       slot.offers = [
         ...slotRegistry[name].offers,   // slot-track level — e.g. ["morning"] or ["*"]
         ...IMPLICIT_DAY_TAGS[dow],       // hardcoded by day-of-week, e.g. ["mon","weekday"]
         ...day.day_offers                // per-day additions via DayTagsModal
       ]
```

`slot.offers` is baked in at `buildCols` time and only refreshes on the next
`week_updated` push or page reload. Mutations that change `slot_registry` or
`day_offers` must trigger a push for the planner to reflect them immediately.

Inbox and Next Week columns have `offers: ["*"]` hardcoded — they always accept
any task.

### `day.day_offers`

Per-day additional offers stored on the `days` table (`{:array, :string}`). Edited
via the DayTagsModal Offers picker. Merged into every day-scoped slot's `offers`
at `buildCols` time. Distinct from `IMPLICIT_DAY_TAGS` (those are derived from
`day_of_week` in `DayTagsModal.tsx` and always present regardless of `day_offers`).

### PubSub live-update contract

Topic: `"worksheets:changed"`. `PlannerChannel` subscribes on join
(`lib/sheetwork_web/channels/planner_channel.ex`). On receiving a message it checks
the `path` and, if relevant, pushes a fresh `week_updated` to the client.

### WebSocket authentication

`UserSocket` authenticates via a short-lived `Phoenix.Token` (24h), **not** the
session cookie. The token is signed server-side and returned by `GET /api/me` as
`socket_token`. The React app passes it as `{ params: { token } }` when constructing
the Phoenix `Socket`. This avoids the session-cookie-for-WebSocket pitfall where the
browser session can be valid for HTTP but the cookie isn't readable by the socket
upgrade handler.

| path value         | trigger                                                |
|--------------------|--------------------------------------------------------|
| ISO date string    | any planner mutation for that week                     |
| `"template"`       | routine template mutated                               |
| `"config"`         | slot_registry or other global config changed           |

Separate topic `"pdf:invalidated"` is for PDF preview refresh only (handled by
`WorksheetLive`, not `PlannerChannel`).

`PdfWorker.invalidate_weekly_cache/0` clears the PDF ETS + Postgres cache but does
**not** broadcast on `"worksheets:changed"` — callers that also need a planner push
must broadcast separately.

## Planner URL Scheme

The URL is the single source of truth for what the planner displays. No
localStorage view state; no date computed at render time.

```
/planner/week/:year/:month/:day          classic week columns (Mon–Sun, DB-anchored)
/planner/week/:year/:month/:day/agenda
/planner/week/:year/:month/:day/worksheet
/planner/week/:year/:month/:day/template
/planner/week/:year/:month/:day/admin
/planner/dense/:year/:month/:day         rolling 7-day window (dense layout + PDF)
/planner/7days/:year/:month/:day         rolling 7-day window
/planner/5days/:year/:month/:day         rolling 5-day window
```

`/` redirects to `/planner/dense/:year/:month/:day` using today's date.

### Key files

| File | Role |
|------|------|
| `App.tsx` | React Router routes; `PlannerRoute` keep-alive wrapper keyed by `viewId\|isoDate` |
| `assets/src/lib/dateNav.ts` | URL ↔ ISO date helpers; `VIEW_SEGMENT_TO_ID` / `VIEW_ID_TO_SEGMENT` maps |
| `WeekLayout.tsx` | Header nav, tab bar; reads `year/month/day` from `useParams` |
| `WeekColumnsPage.tsx` | Planner columns view; receives `{ viewId, windowStart }` |
| `assets/src/lib/plannerViews.tsx` | `PLANNER_VIEWS` array — each view's `render`, `getLayoutProps`, `getDateRange` |

### Date derivation

- **`windowStart`** — the ISO date from the URL; the first day of the visible window.
- **`dbWeekStart = mondayOfIso(windowStart)`** — the Monday of the DB week to fetch.
  Rolling views (dense/7days/5days) can start on any day; the DB week is derived.
- **`nextWeek`** — fetched when the rolling window crosses a Monday boundary.

### Tab navigation behaviour

- **Rolling view tabs** (Dense, 7 Days, 5 Days) always navigate to today's date.
- **Classic tab** navigates to the start of the current week (Monday or Sunday per
  the `week_start_day` app setting, default Monday).
- Sub-tabs (Agenda, Worksheet, etc.) are week-view only and navigate within the
  currently viewed week (`mondayOfIso(isoDate)`).
- Each tab is individually toggleable via Admin → Settings.

## Drag-and-Drop (`WeekColumnsPage.tsx`)

Uses `@dnd-kit/core` + `@dnd-kit/sortable` with a multi-container setup (one
`SortableContext` per slot).

### State model

`cols: DayCol[]` is the single source of truth. It is mutated directly in
`onDragOver` as the user drags — no separate "projection" or "display" state. The
drag overlay is a `DragOverlay` clone; the original item renders as a placeholder
inside the slot to show the gap.

### Drop position rule

**The drop position is always `arrayMove(items, activeIdx, overIdx)`** — exactly
what dnd-kit uses internally to show the visual gap. `over.id` from dnd-kit tells
you which item the active item is currently sitting on; `arrayMove` to that index
is the correct commit. No pointer-Y or midpoint math.

### `onDragOver` vs `onDragEnd` responsibilities

- **`onDragOver`**: mutates `cols` to track gap position. Handles cross-slot moves
  (removes item from source, inserts at `overIndex` in destination) and within-slot
  moves that have already crossed slots (direct `arrayMove`).
- **`onDragEnd`**: commits `position: finalIdx + 1` to the server via `move_task`.
  For within-slot origin-slot drops (item never left its original slot), `onDragOver`
  can't mutate `cols` without triggering a dnd-kit remeasure loop, so `onDragEnd`
  reads `over.id` directly and does one final `arrayMove` before committing.

### Collision detection

Custom `collisionDetection` (module-level, see `collisionDetection` const): uses
`pointerWithin` to find which slot the pointer is in, then `closestCenter` among
items within that slot. Slot droppable IDs are tracked in a module-level `slotIds`
Set populated by `registerSlotId` on each `DroppableSlot` render.

### Debug logging

Controlled via **Admin → Settings → Frontend Logging** (Off / Normal / Verbose).
The level is stored in `app_settings.fe_debug_level` and read by `PlannerChannel` on join.

When active, the planner channel forwards to the Phoenix terminal (`[fe]` prefix) and
`tmp/fe_debug.log`:
- `console.log`, `console.warn` (`[warn]`), `console.error` (`[error]`)
- Uncaught exceptions (`[uncaught]`) and unhandled promise rejections (`[unhandled rejection]`)
- DnD events: drag start, card roster, every gap mutation, final drop commit

Verbose adds per-gap `onDragOver` detail (tagged `[v]` in the log file).

## Elixir → Rust Boundary

`Sheetwork.Pdf.render(doc)` serializes `doc.data` to JSON and passes it to the NIF.
The Rust side decodes it, builds a Typst source string, compiles via the `typst` crate,
and returns PDF bytes. The NIF creates a fresh `SheetworkWorld` per call (no
cross-request file caching).

The NIF itself lives in a separate repo, [sheetwork-pdf](https://github.com/ben-miller/sheetwork-pdf),
consumed here as a local path dependency (`{:sheetwork_pdf, path: "../sheetwork-pdf"}`)
so it can also be used by `sheetwork-sandbox`. `sheetwork_typst_path` — the path to the
`@local/sheetwork:0.1.0` Typst package — is configured under `:sheetwork_pdf` (the
dependency's own app name, not `:sheetwork`) since the NIF reads its own app's config
regardless of which app depends on it. In dev/test this points at the sibling
`sheetwork-typst` repo.

## Key Design Decisions

**Why a unified `tasks` table?**
Moving a task between containers (routine → insertion, etc.) is a single column
update. No nulling out multiple FKs, no data migration.

**Why `Sheetwork.Scheduling` as a pure module?**
The same scheduling logic (tag filtering, slot expansion, ordering) was duplicated
between `Doc.Builder` and `WeekSerializer` with subtle divergences. Extracting it
to a pure module makes it testable without DB fixtures and eliminates the drift.

**Why snapshot for tomorrow instead of today?**
Template mutations (drag reorder, YAML edits, create/delete) take effect starting
tomorrow. Today's schedule is already set. Snapshotting for tomorrow ensures today's
column always shows a frozen pre-mutation state, while tomorrow+ shows the new order.

**Why JSON at the NIF boundary?**
JSON is the simplest stable contract between Elixir and Rust. It can be swapped
for MessagePack if performance becomes a concern.

**Why sort by `order_key` (string) rather than an integer position?**
Lexicographic string ordering allows inserting items between existing ones without
renumbering the whole list — important for drag-and-drop reordering in the planner UI.

## Database Backups

Automated dumps are written to `~/backups/sheetwork/` every 2 hours as
`sheetwork_YYYYMMDD_HHMM.dump` (pg_dump custom format).

To restore data from a backup without wiping the current DB, load it into a
temporary database and pull what you need from there:

```bash
# Load into a temp DB
createdb sheetwork_restore
pg_restore -d sheetwork_restore --no-privileges --no-owner ~/backups/sheetwork/<file>.dump

# Inspect / extract selectively
psql sheetwork_restore -c "SELECT ..."

# Clean up
dropdb sheetwork_restore
```

`dblink` (enabled in `sheetwork_dev`) lets you INSERT directly from the restore
DB into the live DB within a PL/pgSQL block if you need to migrate specific rows
without touching the rest of the schema.
