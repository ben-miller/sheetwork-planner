# Plan: Sheetwork — Phase 2: Elixir Data Model + YAML Parsing

## Status: COMPLETE ✓

## Context

Phase 1 (hello PDF skeleton) is complete. Phase 2 migrates business logic
from Typst into Elixir and introduces a proper data model that both the CLI
pipeline and the future web UI will share. The `just compile` pipeline in the
worksheets repo is **not touched** — it continues to work as-is during this phase.

---

## What changes in Phase 2

- Business logic migrates from `tags.typ` / `lib.typ` → Elixir
- NIF accepts a resolved doc (JSON), not a YAML path
- sheetwork-lib gains pure visual renderers (`render.typ`, `weekly_render.typ`)
  that consume pre-resolved data (no business logic)
- The worksheets `render.typ` pipeline is untouched

---

## Architecture

```
YAML file ──┐
            ▼
  Sheetwork.Doc.Builder.from_yaml_file/1
            │  base merging, tag filtering,
            │  insert expansion, date generation
            ▼
  %Sheetwork.Doc{template, data}
            │  Jason.encode!(data)
            ▼
  Sheetwork.Pdf.render(doc_json, pkg_path)  ← NIF
            │
            ▼
  Rust: JSON → Typst source literal
        (calls basic_template/weekly_render from sheetwork-lib)
            │
            ▼
  typst::compile → PDF bytes
```

---

## Steps

### 1. sheetwork-lib: add pure visual renderers ✓

**`render.typ`** — Extract `render_title`, `render_section_item`, `render_section`
from `lib.typ` into a standalone module so both `lib.typ` and `weekly_render.typ`
can import them without circular dependency.

**`weekly_render.typ`** — Pure visual weekly renderer. Takes pre-resolved data
dict (no business logic). Exported from lib.typ as `weekly_render`.

**`lib.typ`** — Import from `render.typ` instead of inlining; import+export `weekly_render`.

### 2. Elixir: add yaml_elixir dep

`mix.exs`: `{:yaml_elixir, "~> 2.11"}`

### 3. Elixir: `Sheetwork.Doc.Tags`

Port of `tags.typ` logic:
- `compute_day_tags(date, config)` → list of tag strings
- `compute_day_inserts(date, config)` → map of name → items
- `expand_inserts(items, inserts)` → expanded items list
- `matches_tags?(item, tags)` → boolean
- `filter_items(items, tags)` → filtered list
- `filter_section(section, tags)` → filtered section map

### 4. Elixir: `Sheetwork.Doc`

```elixir
defstruct [:template, :data]
def to_json(%Doc{data: data}), do: Jason.encode!(data)
```

### 5. Elixir: `Sheetwork.Doc.Builder`

- `from_yaml_file(path)` — loads YAML, merges base if present, resolves
- `from_data(map)` — resolves a pre-loaded map
- For "basic": pass-through (no business logic needed)
- For "weekly": compute dates, tags, inserts; produce resolved days array

Resolved weekly data shape:
```json
{
  "template": "weekly",
  "week_header": "Week of February 9-15, 2026",
  "quote": {"text": "...", "author": "..."},
  "core_habits": [...],
  "all_day_tags": [["mon","weekday","class"], ...],
  "col_labels": ["Monday", "Tuesday", ...],
  "blanklist_width": "85%",
  "reflection_item_height": "8em",
  "days": [
    {
      "date_long": "Monday, February 9th, 2026",
      "date_short": "Mon, Feb 9",
      "task_names": ["..."],
      "tag_list": ["class", "dermaroller"],
      "checklist_section": {...},
      "reflection_items": [...]
    },
    ...
  ]
}
```

### 6. Elixir: `Sheetwork.Pdf.render/2`

Add NIF stub and a public `render/1` convenience wrapper that reads
`sheetwork_lib_path` from application config.

### 7. Config: `:sheetwork_lib_path`

`config/config.exs`: default to the Typst local package location.
Override in `config/dev.exs` and `config/test.exs` to point at the
git repo directly.

### 8. Rust: `SheetworkWorld`

Enhanced `World` implementation that:
- Serves the generated main source from memory
- Resolves `@local/sheetwork:0.1.0` package files from `package_root` on disk
- Caches loaded sources in a `Mutex<HashMap>`

### 9. Rust: `render_doc` NIF

```rust
fn render_doc(doc_json: String, package_path: String) -> Result<Binary, Error>
```

- Parse JSON doc
- Dispatch to `generate_basic_source` or `generate_weekly_source`
- Compile with `SheetworkWorld`
- Return PDF bytes

### 10. Rust: Typst source generation

`to_typst(value)` — recursive JSON→Typst literal serializer
- null → `none`, bool → `true`/`false`, string → `"..."` (with escaping)
- array → `(a, b, c)` (trailing comma for single-element arrays)
- object → `(key: value, ...)` or `(:)` for empty

For "basic": `#import "..."; #let data = <literal>; #basic_template(data)`
For "weekly": same but calls `#weekly_render(data)`

---

## Files changed

### sheetwork-lib (`/Users/bmiller/src/projects/sheetwork-lib/`)
- `render.typ` ← new
- `weekly_render.typ` ← new
- `lib.typ` ← updated

### sheetwork (`/Users/bmiller/src/projects/sheetwork/`)
- `PLAN-phase2-elixir-data-model.md` ← this file
- `mix.exs` ← add yaml_elixir
- `mix.lock` ← updated
- `config/config.exs` ← add sheetwork_lib_path
- `lib/sheetwork/doc/tags.ex` ← new
- `lib/sheetwork/doc.ex` ← new
- `lib/sheetwork/doc/builder.ex` ← new
- `lib/sheetwork/pdf.ex` ← add render/2
- `test/sheetwork/doc/tags_test.exs` ← new
- `test/sheetwork/doc/builder_test.exs` ← new
- `native/sheetwork_pdf/Cargo.toml` ← add serde_json
- `native/sheetwork_pdf/src/lib.rs` ← add SheetworkWorld + render_doc
