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

### Routine-level keys

In addition to `items:`, a routine block supports:

| Key | Effect |
|-----|--------|
| `only: [tag1, tag2]` | Routine only appears on days that have all listed tags |
| `except: [tag1]` | Routine is hidden on days with any listed tag |
| `column: N` | 0-indexed column assignment for `layout-pinned` days (0 = left, 1 = middle, 2 = right) |
| `highlight: true` | Routine name separator is rendered highlighted |
| `important: true` | Routine name separator is rendered as important |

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

## Behavioral day flags

Each day has two behavioral flags stored as columns on the `days` table:

| Field | Values | Effect |
|-------|--------|--------|
| `layout` | `"pinned"` \| `"crammed"` \| `nil` | Controls PDF column layout. `nil` = flow (default). `"crammed"` = items distributed individually across columns (no routine grouping). `"pinned"` = explicit column layout; each routine must have a `column:` (0-indexed) or it is flagged as an error. |
| `exclude_agenda` | `true` \| `false` | Suppresses the agenda line (day items) in the PDF for that day. |

These flags are displayed as tag-style badges in the planner UI (e.g. `layout-pinned`, `exclude-agenda`) but are not stored as context-tags.

For YAML-based rendering, set them via the day's `tags` list: `layout-pinned`, `layout-crammed`, or `exclude-agenda` — the parser promotes them to the corresponding day fields.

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

## Local macOS deployment

> **This is not a standard production deployment.** The app is served directly
> from a local Mac checkout via `mix phx.server`, managed by a launchd agent,
> with Cloudflare Tunnel routing public traffic to `localhost:4000`. There is
> no release build, Docker container, or remote server involved.

### First-time setup

**1. Create `~/web/sheetwork/.env`** with the production environment variables:

```
PHX_HOST=sheetwork.app
PHX_SERVER=true
PORT=4000
MIX_ENV=prod
DATABASE_URL=ecto://bmiller@localhost/sheetwork_prod
SECRET_KEY_BASE=...
RESEND_API_KEY=...
```

**2. Install the launchd agent.** Create
`~/Library/LaunchAgents/com.bmiller.sheetwork.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.bmiller.sheetwork</string>

  <key>ProgramArguments</key>
  <array>
    <string>/bin/sh</string>
    <string>/Users/bmiller/web/sheetwork/scripts/start-local-macos.sh</string>
  </array>

  <key>WorkingDirectory</key>
  <string>/Users/bmiller/web/sheetwork</string>

  <key>KeepAlive</key>
  <true/>

  <key>RunAtLoad</key>
  <true/>

  <key>StandardOutPath</key>
  <string>/Users/bmiller/web/sheetwork/log/server.log</string>

  <key>StandardErrorPath</key>
  <string>/Users/bmiller/web/sheetwork/log/server.log</string>
</dict>
</plist>
```

Then load it:

```bash
mkdir -p ~/web/sheetwork/log
launchctl load ~/Library/LaunchAgents/com.bmiller.sheetwork.plist
```

### Deploying

From the prod checkout (`~/web/sheetwork`):

```bash
./scripts/deploy-local-macos.sh
```

This pulls `origin/main`, recompiles, rebuilds assets, runs migrations, and
restarts the launchd-managed server.

### Checking server status

```bash
# View recent logs
tail -f ~/web/sheetwork/log/server.log

# Check launchd status
launchctl list | grep sheetwork

# Manually stop / start
launchctl stop com.bmiller.sheetwork
launchctl start com.bmiller.sheetwork
```

## Dependency on sheetwork-lib

The Rust NIF loads `@local/sheetwork:0.1.0` from the path in
`sheetwork_lib_path`. In dev/test this points at
`../../sheetwork-lib` (the sibling git repo). In production it should
point at the installed Typst local package:

```
~/Library/Application Support/typst/packages/local/sheetwork/0.1.0/
```

Install it from the sheetwork-lib repo with `just install`.
