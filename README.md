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

## Dependency on sheetwork-lib

The Rust NIF loads `@local/sheetwork:0.1.0` from the path in
`sheetwork_lib_path`. In dev/test this points at
`../../sheetwork-lib` (the sibling git repo). In production it should
point at the installed Typst local package:

```
~/Library/Application Support/typst/packages/local/sheetwork/0.1.0/
```

Install it from the sheetwork-lib repo with `just install`.
