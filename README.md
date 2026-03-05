# Sheetwork

Elixir/Phoenix + Rust (Rustler/Typst) worksheet PDF generator.

## Architecture

```
YAML file ──┐
            ▼
  Sheetwork.Doc.Builder      ← Elixir: YAML parsing, base merging,
            │                   tag filtering, insert expansion
            ▼
  %Sheetwork.Doc{}
            │  Jason.encode!(data)
            ▼
  Sheetwork.Pdf.render/2     ← Rust NIF: JSON → Typst source → PDF
            │
            ▼
         PDF bytes
```

Business logic (tag filtering, insert expansion, date generation) lives entirely
in Elixir. The Rust NIF is a pure visual renderer — it serializes the resolved
doc as a Typst literal and compiles it using sheetwork-lib.

See `docs/architecture.md` for the full roadmap.

## Data model

Weekly data is stored across several tables. The key design is a unified `tasks`
table and a `containers` join table:

```
routines    ──owns──► container ◄──── tasks
insertions  ──owns──►     "    ◄──── tasks
week_slots  ──owns──►     "    ◄──── tasks
```

**`containers`** — a single FK target so tasks don't need separate nullable
foreign keys for each container type. Each container row is owned by exactly
one source entity (routine, insertion, or week slot).

**`tasks`** — unified replacement for the old `checklist_items`, `hints`, and
`week_slot_items` tables. A task has a `kind` (`:item`, `:hint`, `:separator`,
`:slot`), a `container_id`, an optional `parent_id` for nested items, and an
`order_key` (zero-padded decimal string) for lexicographic ordering.

Moving a task between containers is a single column update:
```sql
UPDATE tasks SET container_id = <target_container_id> WHERE id = <task_id>;
```

Source entities carry additional metadata that doesn't belong on containers:
- `routines` — `kind`, `position`, `only_tags`, `except_tags`, `separator`
- `insertions` — `name`, `display_name`, `day_id`
- `week_slots` — `slot_type`, `position`, `week_id`

## Modules

| Module | Description |
|--------|-------------|
| `Sheetwork.Doc` | Resolved doc struct + JSON serialization |
| `Sheetwork.Doc.Builder` | Builds a doc from a YAML file or map |
| `Sheetwork.Doc.Tags` | Tag filtering and insert expansion (port of `tags.typ`) |
| `Sheetwork.Pdf` | Rustler NIF — compiles Typst source to PDF bytes |

## Rendering a worksheet

### Basic templates

Basic YAML files have no `base:` key. Pass the path directly:

```elixir
doc = Sheetwork.Doc.Builder.from_yaml_file("/path/to/worksheet.yml")
pdf = Sheetwork.Pdf.render(doc)
File.write!("/tmp/out.pdf", pdf)
```

### Weekly templates (from the worksheets repo)

Weekly instance files have `base: templates/weekly.yml`, which is a path
relative to the **worksheets repo root** (not the instance file's directory).
Pass `root_dir:` to resolve it correctly:

```elixir
ws = "/path/to/worksheets"

doc = Sheetwork.Doc.Builder.from_yaml_file(
  "#{ws}/worksheets/weekly/week-2026-02-09.yml",
  root_dir: ws
)
pdf = Sheetwork.Pdf.render(doc)
File.write!("/tmp/week.pdf", pdf)
```

`root_dir` defaults to the instance file's own directory. Set it to the
project root whenever `base:` paths are project-relative (as they are in
the worksheets repo).

### Configuration

`sheetwork_lib_path` in application config points at the installed
sheetwork-lib package. In dev/test it is set to the sibling git repo
so edits are picked up immediately. `Sheetwork.Pdf.render/1` reads this
automatically; `render/2` takes the path explicitly.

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

### Auto-reload (dev)

Navigate to `/worksheets/weekly/:name/view` instead of the raw PDF URL.
This is a LiveView (`SheetworkWeb.WorksheetLive`) that wraps the PDF route
in a full-screen `<iframe>` with a `?t=` cache-busting param.

`Sheetwork.FileWatcher` (GenServer) watches the dirs in `config :sheetwork,
:watch_dirs` via the `file_system` library and broadcasts on PubSub topic
`"worksheets:changed"` on any file event. The LiveView subscribes and bumps
`t` on each broadcast, triggering an iframe reload.

`watch_dirs` includes `lib/` so **Elixir source changes also trigger a reload**:
file save → ETS cache cleared → iframe refreshes → `Phoenix.CodeReloader`
recompiles → fresh render with new code.

A **Reload** button (top-right of the page) manually bumps `t` as a fallback.

The NIF creates a fresh `SheetworkWorld` per render call with an empty
`source_cache` — no cross-request file caching. Every request reads `.typ`
files from disk.

## YAML key conventions

In `daily_checklist_section.routines`, each routine is a **named group** that can
carry its own `only:`/`except:` tag constraints:

```yaml
routines:
  - routine: "7:00 PM"    # display label for the routine group
    except: [night-out]   # entire routine hidden on night-out days
    items:
      - text: Dinner
        except: [eat-out]
      - Clean room

  - hint_block: Break     # hint-only block (no checkboxes)
    hints:
      - Dance
      - Do Nothing
```

Key rules:
- **Routines** use `routine:` as the label key (`name:` also accepted for compat).
  `only:`/`except:` on a routine filters the entire group for a given day.
- **Hint blocks** use `hint_block:` as the label key with a `hints:` list.
  Optional `separator:` emits a breakthrough divider at the column bottom.
- **Checklist items** use `text:` as the text key. Items inside a routine's `items:`
  list use `text:`, not `routine:`.
- **Insertion items** (in `days.*.insertions`) accept both `text:` and `name:`.
  They also support a nested `items:` list for sub-checklists.

## Dependency on sheetwork-lib

The Rust NIF loads `@local/sheetwork:0.1.0` from the path in
`sheetwork_lib_path`. In dev/test this points at
`../../sheetwork-lib` (the sibling git repo). In production it should
point at the installed Typst local package:

```
~/Library/Application Support/typst/packages/local/sheetwork/0.1.0/
```

Install it from the sheetwork-lib repo with `just install`.
