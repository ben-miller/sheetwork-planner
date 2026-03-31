# Sheetwork

Elixir/Phoenix + Rust (Rustler/Typst) worksheet PDF generator.

## Architecture

```
DB (Repo.preload) ──► Scheduling.resolve_week(%Week{})
                               │
                       %ResolvedWeek{days, week_slots, ...}
                               │
                       Doc.Builder.from_week/1
                               │  Jason.encode!(data)
                               ▼
                       Sheetwork.Pdf.render/2     ← Rust NIF: JSON → Typst source → PDF
                               │
                               ▼
                            PDF bytes
```

Business logic (tag filtering, slot expansion, scheduling resolution) lives entirely
in Elixir. The Rust NIF is a pure visual renderer — it serializes the resolved
doc as a Typst literal and compiles it using sheetwork-lib.

See `docs/architecture.md` for the full module map and design decisions.

## Data model

Weekly data is stored across several tables. The key design is a unified `tasks`
table and a `containers` join table:

```
routine_template ──owns──► container ◄──── tasks  (routines + their items)
insertions       ──owns──►     "    ◄──── tasks  (day's scheduled items)
week_slots       ──owns──►     "    ◄──── tasks  (movies, albums, etc.)
```

**`containers`** — a single FK target so tasks don't need separate nullable
foreign keys for each container type. Each container row is owned by exactly
one source entity.

**`tasks`** — unified table for all item types. A task has a `kind`
(`:item`, `:hint`, `:separator`, `:slot`, `:routine`), a `container_id`,
an optional `parent_id` for nested items, and an `order_key`
(zero-padded decimal string) for lexicographic ordering.

**`routine_template`** — a single global template whose container holds root
`Task` rows (each is a routine) with nested children (the items). Edited
via the template tab in the web UI. Snapshotted on every mutation so past
days can render the template as it was at that time.

Source entities carry metadata that doesn't belong on containers:
- `insertions` — `name`, `display_name`, `day_id`
- `week_slots` — `slot_type`, `position`, `week_id`

## Template item types

Within a routine's `items` list, items can be:

| Syntax | Kind | Effect |
|--------|------|--------|
| `- Buy milk` | `:item` | Normal checklist item |
| `- "___"` | `:spacer` | Blank underlined write-in field |
| `- separator:` | `:separator` | Horizontal divider (no label) |
| `- separator: Label` | `:separator` | Named section divider |
| `- insert: slot_name` | `:slot` | Inline slot insertion point |

**Tip: visual gap between routines.** A named separator followed by a spacer creates a labeled section footer with a write-in line below it — useful for padding between dense routines in the PDF:

```yaml
routine: 5:30 PM
items:
  - Run
  - Shower
  - separator: Done
  - "___"
```

The `separator: Done` draws a divider labelled "Done"; the `"___"` adds a blank line beneath it, giving visual breathing room before the next routine starts.

## Special day tags

Some tag names are recognized by the rendering pipeline as behavioral flags.
They are not pre-defined in the DB — just add them to a day like any other tag.

| Tag | Effect |
|-----|--------|
| `exclude-agenda` | Suppresses the agenda line (day items) in the PDF for that day. |
| `layout-cram` | Disables routine-grouping in the flow layout. Items are distributed across columns individually, so column cuts can fall mid-routine. |

## Development

```bash
mix setup          # install deps + build assets
mix phx.server     # start Phoenix

mix test           # run tests
mix compile        # compile Elixir + Rust (needed before mix run if sources changed)
```

**Important**: if you change Elixir or Rust source, run `mix compile` before
`mix run`. Running `mix run` without pre-compiling triggers a Rust recompile
mid-process, which combined with font loading can OOM-kill the VM.

## Dependency on sheetwork-lib

The Rust NIF loads `@local/sheetwork:0.1.0` from the path in
`sheetwork_lib_path`. In dev/test this points at
`../../sheetwork-lib` (the sibling git repo). In production it should
point at the installed Typst local package:

```
~/Library/Application Support/typst/packages/local/sheetwork/0.1.0/
```

Install it from the sheetwork-lib repo with `just install`.
