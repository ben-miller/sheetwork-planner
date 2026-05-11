# Plan: CV/Resume Worksheets Integration

Integrate resume variants into the sheetwork worksheets system, with support for
arbitrary directory nesting in the worksheets browser.

## Goals

- Resume YAMLs live as plain files in the worksheets repo — git-tracked, editable
  from any tool, no database involvement.
- `/worksheets` browser reflects the actual filesystem tree (unlimited depth).
- Editing a YAML file triggers a live PDF refresh in the browser automatically.
- New resume variants are created by dropping a new `.yml` file; they appear instantly.
- A `cv` Typst template renders the resume via the existing NIF pipeline.

## Part 1: Recursive directory tree (worksheets system)

This is independent of resumes and benefits all worksheets.

### 1a. Wildcard routing

Replace the two-level `:category/:name` routes with wildcard paths.

**Before:**
```elixir
get  "/worksheets/:category/:name",      PdfController, :show
live "/worksheets/:category/:name/view", WorksheetLive
```

**After:**
```elixir
live "/worksheets",           WorksheetIndexLive
get  "/worksheets/pdf/*path", PdfController, :show   # raw PDF, iframes only
live "/worksheets/*path",     WorksheetLive           # natural user-facing URL
```

Phoenix requires `*path` to be the last segment, so qualifiers must be prefixes,
not suffixes. The `pdf` prefix is an implementation detail used only by iframes
inside `WorksheetLive`. The user-facing URL for any worksheet is simply
`/worksheets/resumes/software-engineer/cv-main`. The `get` route must be declared
before the `live` wildcard so Phoenix matches it first.

### 1b. PdfController

`show/2` receives `%{"path" => segments}` where `segments` is a list.

```elixir
def show(conn, %{"path" => segments}) do
  name = List.last(segments)
  category = segments |> Enum.drop(-1) |> Enum.join("/")
  # rest of logic is identical, just build the fs path from segments
  ws = Application.fetch_env!(:sheetwork, :worksheets_path)
  path = Path.join([ws, "worksheets"] ++ segments) <> ".yml"
  ...
end
```

The weekly special-case (`category == "weekly"`) becomes `List.first(segments) == "weekly"`.

### 1c. WorksheetLive

Receives `%{"path" => segments}`. Passes the joined path to the iframe:

```elixir
def mount(%{"path" => segments}, _session, socket) do
  path = Enum.join(segments, "/")
  {:ok, assign(socket, path: path, t: ...)}
end
```

Iframe src: `/worksheets/pdf/#{path}?t=#{t}`. The live view URL (what the browser shows) is `/worksheets/#{path}`.

### 1d. WorksheetIndexLive — recursive scan

Replace the flat `File.ls!` walk with a recursive tree builder:

```elixir
defp scan_dir(dir) do
  File.ls!(dir)
  |> Enum.sort()
  |> Enum.flat_map(fn entry ->
    full = Path.join(dir, entry)
    cond do
      File.dir?(full)             -> [{:dir, entry, scan_dir(full)}]
      String.ends_with?(entry, ".yml") ->
        [{:file, String.replace_suffix(entry, ".yml", "")}]
      true -> []
    end
  end)
end
```

Returns a nested structure:
```
[
  {:dir, "resumes", [
    {:dir, "software-engineer", [
      {:file, "cv-main"},
      {:file, "cv-acme"},
    ]},
    {:dir, "academia", [
      {:file, "cv-japan"},
    ]},
  ]},
  {:dir, "weekly", [...]}
]
```

The sidebar renders this recursively with nested `<details>` elements.
Selection state uses the full path list as the key (`["resumes", "software-engineer", "cv-main"]`).
Iframe src: `/worksheets/pdf/resumes/software-engineer/cv-main?t=#{t}`.
Nav link (sidebar): `/worksheets/resumes/software-engineer/cv-main`.

### 1e. FileWatcher path broadcast

No change needed. FileWatcher already broadcasts on any file event under the
watched dirs. `WorksheetIndexLive` re-scans on each broadcast.

---

## Part 2: CV template

### 2a. Resume YAML layout

Resume files live in the worksheets repo under `worksheets/resumes/`. Subdirectory
structure is arbitrary — mirrors logical grouping:

```
worksheets/
  resumes/
    software-engineer/
      cv-main.yml
      cv-acme-corp.yml
    academia/
      cv-japan.yml
```

Each file is the standard imprecv schema **plus one field**:

```yaml
template: cv          # ← tells the NIF which template to use

personal:
  name: Benjamin Miller
  email: ...
  ...
work:
  - organization: ...
    positions:
      - ...
education:
  - ...
skills:
  - ...
```

No other changes to the YAML schema. Existing `info.yml` files from imprecv can be
copied in directly after adding the `template: cv` line.

### 2b. sheetwork-lib — `cv.typ`

Add `cv.typ` to sheetwork-lib. This is a port of imprecv's `lib/cv.typ`, adapted
to accept a Typst `data` dict instead of reading a YAML file:

```typst
// cv.typ — resume rendering, ported from imprecv
#let cv_render(data) = {
  // heading, work, education, skills — same logic as imprecv lib/cv.typ
  // data.personal, data.work, data.education, data.skills, data.languages
}
```

Export `cv_render` from `lib.typ` alongside `weekly_render` and `basic_template`.

The imprecv utility functions (`monthname`, `strpdate`, `daterange`) can be moved
into sheetwork-lib's existing `utils.typ` or kept in `cv.typ`.

Cover letter is out of scope for this plan. Can be added as a separate `cv_cover`
template later.

### 2c. Rust NIF — `"cv"` case

In `native/sheetwork_pdf/src/lib.rs`, add one function and one match arm:

```rust
fn generate_cv_source(data: &Value) -> String {
    format!(
        "#import \"@local/sheetwork:0.1.0\": *\n\n#let data = {}\n\n#cv_render(data)\n",
        to_typst(data)
    )
}

// in render():
let source = match template {
    "basic"  => generate_basic_source(&data),
    "weekly" => generate_weekly_source(&data),
    "cv"     => generate_cv_source(&data),         // ← add this
    _        => return Err(rustler::Error::Atom("unknown_template")),
};
```

Requires `mix compile` (triggers Rust recompile, ~2-3 min first time).

---

## Implementation order

1. **Routing + PdfController + WorksheetLive** (Part 1a–1c) — no Rust, no sheetwork-lib
2. **WorksheetIndexLive recursive scan + tree UI** (Part 1d) — self-contained LiveView change
3. **sheetwork-lib `cv.typ`** (Part 2b) — Typst only, testable with `just compile`
4. **Rust NIF `"cv"` case** (Part 2c) — triggers recompile, do last
5. **Add resume YAMLs to worksheets repo** — drop files, verify end-to-end

Steps 1–2 can be done and merged independently of the CV template work.

---

## Out of scope

- Cover letter rendering (`cv_cover` template) — addable later
- YAML editing UI in the browser — plain file editing is the intended workflow
- Schema validation in the UI — the imprecv JSON schema works in any editor
- DB storage of resumes — not needed, files are the source of truth
