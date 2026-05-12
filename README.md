# Sheetwork

A personal productivity system built around printable daily checklists. The idea is to combine the tangibility of paper with the flexibility of software - daily agendas are programmatically generated from a YAML-based template DSL, rendered to printable PDFs, and managed through a Trello-like drag-and-drop web UI.

## Tech stack

- **Backend**: Elixir / Phoenix, PostgreSQL
- **Frontend**: React, TypeScript, dnd-kit (drag-and-drop)
- **PDF rendering**: Rust NIF (Rustler) embedding the Typst typesetting engine
- **Real-time**: Phoenix channels (WebSockets)
- **Deployment**: Served locally, exposed via Cloudflare Tunnel

## How it works

The scheduling pipeline runs entirely in Elixir. A weekly template defines recurring routines with tag-based conditional logic - routines appear or hide based on which context tags are active on a given day. The resolved schedule is serialized to JSON and handed off to a Rust NIF, which generates Typst source code and compiles it to a PDF in-process.

```
DB ──► Scheduling.resolve_week()
              │
       %ResolvedWeek{}
              │
       Doc.Builder.from_week()
              │  JSON
              ▼
       Rust NIF: JSON → Typst source → PDF bytes
```

The web UI lets you plan the week interactively - drag tasks between slots, add day-specific tasks, edit the template - with changes synced in real time via Phoenix channels.

## Interesting technical decisions

**Rust NIF for PDF generation.** Rather than shelling out to a subprocess, PDF rendering runs inside the Elixir VM via a Rustler NIF. This keeps latency low and avoids the overhead of process management. The Rust layer is intentionally thin - it serializes data as a Typst literal and compiles it using [sheetwork-lib](https://github.com/ben-miller/sheetwork-lib), a companion Typst package that owns all the visual layout logic.

**Unified containers model.** Rather than giving each entity type (routines, day slots, week inbox) its own tasks table or set of nullable FKs, all task lists route through a single `containers` join table. A task has one `container_id`; a container is owned by exactly one parent entity. This keeps the task schema clean and makes ordering and drag-and-drop moves uniform across all slot types.

**Tag-based scheduling.** Days carry context tags (e.g. `mon`, `class`, `commute`). Routines declare `only:` or `except:` tag conditions. The scheduler resolves which routines are visible for each day at query time, without storing that decision in the DB. The same template produces different layouts on different days.

## Development

```bash
mix setup       # install deps, build assets
mix phx.server  # start at localhost:4000
mix test        # run test suite
```

Requires Elixir, Rust (for the NIF), and the [sheetwork-lib](https://github.com/ben-miller/sheetwork-lib) Typst package installed locally.
