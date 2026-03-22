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
- `kind`: `:item`, `:hint`, `:separator`, `:slot`, `:routine`
- `order_key`: zero-padded decimal string for lexicographic ordering
- `parent_id`: nullable self-reference for nested items
- `slot_name`: for `:slot` tasks — names the insertion to expand at render time
- `only_tags` / `except_tags`: day-tag filtering constraints
- `only_insert`: show only when the named insertion slot is non-empty
- Flags: `important`, `appointment`, `core_task`, `highlight`

**`routine_template`** — a single global record whose container holds root `Task`
rows (each is a routine, `kind: :routine` or `:hint_block`) with nested children
(the checklist items). Edited via the template tab in the web UI (YAML editor
per routine). Reordered via drag-and-drop (`TaskMover`).

**`routine_template_snapshots`** — one row per date (`valid_from`). On every
template mutation, a snapshot is upserted for **tomorrow** (not today). This means:
- Today's column uses the most recent snapshot with `valid_from <= today`, which
  reflects the template state before any of today's changes (frozen).
- Template mutations take effect starting tomorrow.
- `Snapshots.load_for_date/1` finds the most recent applicable snapshot.

**`week_slots`** — `slot_type`, `position`; tasks are the slot's items (movies, albums, etc.).

**`insertions`** — `name`, `display_name`, `day_id`; tasks are the day's scheduled items.

## Scheduling Resolution

`Sheetwork.Scheduling` is a pure module (no Repo, no Ecto.Query). It takes
already-loaded structs and returns `%ResolvedWeek{}` / `%ResolvedDay{}`.

Key operations in `resolve_day/2`:
1. Build `day_tag_set` from `day.tags`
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

## Elixir → Rust Boundary

`Sheetwork.Pdf.render(doc)` serializes `doc.data` to JSON and passes it to the NIF.
The Rust side decodes it, builds a Typst source string, compiles via the `typst` crate,
and returns PDF bytes. The NIF creates a fresh `SheetworkWorld` per call (no
cross-request file caching).

`sheetwork_lib_path` in application config points at the `@local/sheetwork:0.1.0`
Typst package. In dev/test this is the sibling `sheetwork-lib` repo.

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
