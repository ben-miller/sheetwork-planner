# Plan: Sheetwork — Hello PDF Skeleton

## Status: COMPLETE ✓

## Context

Starting point for a new Elixir/Phoenix + Rust (Rustler) architecture to replace the current
Typst-only pipeline. Goal for this session: new Phoenix project with the right structure,
the full architectural plan as a doc inside it, and a working Rustler NIF that produces
a minimal "hello" PDF via the Typst crate. No business logic yet.

---

## Steps

### 1. Create Phoenix project ✓

```bash
cd ~/src/projects
mix phx.new sheetwork --no-ecto
```

### 2. Write architecture doc ✓

`docs/architecture.md` — covers stack, module map, data contract, phased roadmap.

### 3. Add Rustler dependency ✓

`mix.exs`: `{:rustler, "~> 0.34"}` (resolved to 0.37.2).

### 4. Generate Rust NIF crate ✓

```bash
mix rustler.new
# module: SheetworkPdf → updated to Elixir.Sheetwork.Pdf in lib.rs
# crate: sheetwork_pdf
```

Creates `native/sheetwork_pdf/` with skeleton.

### 5. Add `typst` crate dependency ✓

`native/sheetwork_pdf/Cargo.toml`:
```toml
typst = "0.14.2"
typst-pdf = "0.14.2"
fontdb = { version = "0.23", default-features = false }
```

### 6. Implement `render_hello` NIF ✓

`native/sheetwork_pdf/src/lib.rs` — implements `MinimalWorld` (the `typst::World` trait),
loads system fonts via `fontdb`, compiles a hardcoded Typst doc, returns PDF bytes.

Key fixes found during implementation:
- `Library::default()` requires `use typst::LibraryExt;` to be in scope
- `OwnedBinary::new()` returns `Option<OwnedBinary>` — must unwrap

### 7. Wire up Elixir wrapper ✓

`lib/sheetwork/pdf.ex`:
```elixir
defmodule Sheetwork.Pdf do
  use Rustler, otp_app: :sheetwork, crate: "sheetwork_pdf"
  def render_hello(), do: :erlang.nif_error(:nif_not_loaded)
end
```

### 8. Smoke test ✓

```
PDF size: 6889 bytes
OK - wrote /tmp/hello.pdf
```
`/tmp/hello.pdf` is a valid PDF document, version 1.7, 1 page.

---

## Verification

`/tmp/hello.pdf` — `file` reports "PDF document, version 1.7, 1 pages". Compile succeeds
with no errors. `mix run` exits cleanly.
