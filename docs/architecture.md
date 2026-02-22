# Sheetwork Architecture

## Overview

Sheetwork is an Elixir/Phoenix application that generates printable worksheet PDFs.
It replaces the previous Typst-only pipeline with a proper web application backed by
a Rust NIF for PDF rendering.

## Stack

| Layer | Technology | Role |
|-------|-----------|------|
| Web UI | Phoenix (LiveView) | Worksheet configuration, preview, download |
| Business logic | Elixir | Weekly assembly, tag resolution, YAML parsing |
| PDF rendering | Rust NIF (Rustler) | Typst compilation → PDF bytes |
| Typst engine | `typst` crate | Layout, typography, PDF output |

## High-Level Flow

```
User/CLI
  │
  ▼
Elixir (Phoenix / Mix task)
  │  build worksheet data structure (sections, items, tags)
  │
  ▼
Sheetwork.Pdf.render(doc_map)     ← Elixir public API
  │
  ▼
NIF: sheetwork_pdf::render        ← Rust / Rustler
  │  1. JSON-decode doc_map
  │  2. Build Typst source string (or use Typst's programmatic API)
  │  3. Compile via typst crate
  │  4. Return PDF bytes
  │
  ▼
Elixir receives binary
  │
  ▼
Phoenix: send_download / File.write!
```

## Module Map

### Elixir (lib/sheetwork/)

| Module | Purpose |
|--------|---------|
| `Sheetwork.Pdf` | Rustler NIF wrapper — `render(doc_map)`, `render_hello()` |
| `Sheetwork.Doc` | Builds the `doc_map` data structure from worksheet config |
| `Sheetwork.Weekly` | Assembles the weekly worksheet (sections, items, date range) |
| `Sheetwork.Tags` | Tag-based conditional filtering (mirrors tags.typ logic) |
| `SheetworkWeb` | Phoenix web layer (download endpoint, optional LiveView UI) |

### Rust (native/sheetwork_pdf/)

| File | Purpose |
|------|---------|
| `src/lib.rs` | NIF entry point — exports `render/1`, `render_hello/0` |
| `src/compiler.rs` | Typst world implementation + compile → PDF bytes |
| `src/template.rs` | Typst source generation from `doc_map` JSON |

## Data Contract

The Elixir → Rust boundary uses a JSON-serializable map (`doc_map`):

```json
{
  "title": "Weekly Worksheet",
  "date": "2026-02-22",
  "paper": "a4",
  "sections": [
    {
      "type": "checklist",
      "title": "Morning Routine",
      "items": [
        { "type": "item", "text": "Exercise" },
        { "type": "item", "text": "Meditate" }
      ]
    }
  ]
}
```

## Phased Roadmap

### Phase 0 (current) — Hello PDF skeleton
- [x] Phoenix project created
- [x] Rustler NIF skeleton
- [x] `render_hello/0` — hardcoded Typst doc → PDF bytes

### Phase 1 — Elixir data layer
- [ ] `Sheetwork.Doc` struct and builder
- [ ] YAML config parsing
- [ ] `Sheetwork.Weekly` assembly

### Phase 2 — Full render pipeline
- [ ] Rust `template.rs` — Typst source from `doc_map`
- [ ] `render/1` NIF accepting `doc_map`
- [ ] Tag-based filtering

### Phase 3 — Web UI
- [ ] Phoenix download endpoint
- [ ] LiveView worksheet builder (optional)

### Phase 4 — Database
- [ ] Ecto + PostgreSQL for worksheet history
- [ ] User accounts (optional)

## Key Design Decisions

### Why Rustler / Rust NIF?

The `typst` crate is the authoritative Typst implementation. Calling it from Elixir
via a NIF gives us direct access to the Typst compiler without spawning a subprocess,
with native performance and type-safe data passing via Rustler.

### Why JSON at the NIF boundary?

JSON is the simplest stable contract between Elixir and Rust. Alternatives
(Erlang terms via `rustler::Term`) are faster but more coupled to Rustler internals.
JSON can be swapped for MessagePack if performance becomes a concern.

### Why `--no-ecto` initially?

The PDF generation core does not require a database. Adding Ecto later is straightforward
and avoids the overhead of configuring a DB for the initial spike.

### Typst source vs. Typst programmatic API

Phase 0–2 generate a Typst source string in Rust and compile it. The Typst crate also
exposes a programmatic content API, but string generation is simpler and keeps the
Typst knowledge in one place (easier to test and debug).
