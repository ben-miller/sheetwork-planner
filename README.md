# Sheetwork

A personal productivity system built around printable daily checklists. The idea is to combine the tangibility of paper with the flexibility of software - daily agendas are programmatically generated from a YAML-based template DSL, rendered to printable PDFs, and managed through a Trello-like drag-and-drop web UI.

## Development

```bash
mix setup       # install deps, build assets
mix phx.server  # start at localhost:4000
mix test        # run test suite
```

Requires Elixir, Rust (for the NIF), and the [sheetwork-lib](https://github.com/ben-miller/sheetwork-lib) Typst package installed locally.
