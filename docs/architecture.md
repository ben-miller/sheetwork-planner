# Sheetwork Architecture

## Overview

Sheetwork is an Elixir/Phoenix application that generates printable worksheet PDFs.
Business logic (scheduling resolution, tag filtering, slot expansion) lives entirely
in Elixir. A Rust NIF handles the final Typst compilation step.

## Stack

| Layer | Technology | Role |
|-------|-----------|------|
| Web UI | Phoenix (LiveView) | Worksheet preview, planner, admin |
| Scheduling | Elixir (`Sheetwork.Scheduling`) | Tag filtering, slot expansion, ordering |
| PDF assembly | Elixir (`Doc.Builder`) | Resolves `%Week{}` → Typst-format map |
| PDF rendering | Rust NIF (Rustler) | JSON → Typst source → PDF bytes |
| Database | PostgreSQL + Ecto | Weeks, days, routines, tasks, insertions |

## High-Level Flow

Two render paths converge at `Doc.Builder.from_week/1`:

```
YAML file ──► Importer.parse_weekly_map ──► %Week{} ─┐
                                                      ├──► Doc.Builder.from_week
DB (Repo.preload) ────────────────────────────────────┘        │
                                                               ▼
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
| `Sheetwork.Importer` | Parses YAML into in-memory `%Week{}` structs |
| `Sheetwork.Scheduling` | Pure scheduling resolution: tag filtering, slot expansion, ordering |
| `Sheetwork.Doc.Builder` | Converts `%Week{}` → Typst-format map via `Scheduling` |
| `Sheetwork.Doc` | `%Doc{}` struct + `to_json/1` serialization |
| `Sheetwork.Pdf` | Rustler NIF — `render(doc)` → PDF bytes |
| `Sheetwork.PdfWorker` | GenServer: serializes renders, in-memory PDF cache, PubSub invalidation |

### Web layer

| Module | Purpose |
|--------|---------|
| `SheetworkWeb.PdfController` | Serves rendered PDFs |
| `SheetworkWeb.WorksheetLive` | Full-screen iframe preview with live reload |
| `SheetworkWeb.WorksheetIndexLive` | Worksheet explorer |
| `SheetworkWeb.WeekSerializer` | Week → JSON for PlannerChannel / WeekController |
| `SheetworkWeb.PlannerChannel` | Phoenix Channel for the weekly planner UI |

### Support

| Module | Purpose |
|--------|---------|
| `Sheetwork.FileWatcher` | Watches YAML dirs + `lib/`; broadcasts `"worksheets:changed"` on PubSub |
| `Sheetwork.Doc.Tags` | Tag filtering port of `tags.typ` (used by the YAML render path) |

## Data Model

Weekly data is stored across several tables. The key design is a unified `tasks`
table and a `containers` join table:

```
routines    ──owns──► container ◄──── tasks
insertions  ──owns──►     "    ◄──── tasks
week_slots  ──owns──►     "    ◄──── tasks
```

**`containers`** — single FK target so tasks don't need separate nullable FKs per
container type. Each container is owned by exactly one source entity.

**`tasks`** — unified table for all item types. Fields:
- `kind`: `:item`, `:hint`, `:separator`, `:slot`
- `order_key`: zero-padded decimal string for lexicographic ordering
- `parent_id`: nullable self-reference for nested items
- `slot_name`: for `:slot` tasks — names the insertion to expand at render time
- `only_tags` / `except_tags`: day-tag filtering constraints
- `only_insert`: show only when the named insertion slot is non-empty
- Flags: `important`, `appointment`, `core_task`, `highlight`

**`routines`** — `kind` (`:routine` or `:hint_block`), `position`, `only_tags`, `except_tags`, `separator`.

**`week_slots`** — `slot_type`, `position`; tasks are the slot's items (movies, albums, etc.).

**`insertions`** — `name`, `display_name`, `day_id`; tasks are the day's scheduled items.

## Scheduling Resolution

`Sheetwork.Scheduling` is a pure module (no Repo, no Ecto.Query). It takes
already-loaded structs and returns `%ResolvedWeek{}` / `%ResolvedDay{}`.

Key operations in `resolve_day/2`:
1. Build `day_tag_set` from `day.tags`
2. **Sort routines by position** — fixes ordering bug when building PDFs
3. Filter routines: reject "Core Habits" and "Reflection", apply tag constraints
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

**Why JSON at the NIF boundary?**
JSON is the simplest stable contract between Elixir and Rust. It can be swapped
for MessagePack if performance becomes a concern.

**Why sort by `order_key` (string) rather than an integer position?**
Lexicographic string ordering allows inserting items between existing ones without
renumbering the whole list — important for drag-and-drop reordering in the planner UI.
