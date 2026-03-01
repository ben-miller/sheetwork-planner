# Plan: Error Propagation & UI Error Handling

Not yet scheduled. Captures the problem space before designing a solution.

## Problem

The app currently surfaces errors as 500 responses or server crashes with no
user-visible feedback. Two failure classes have been observed:

1. **YAML syntax errors** — `YamlElixir.ParsingError` raised during
   `Doc.Builder.from_yaml_file/2`. The worksheet file is malformed (e.g. an
   unclosed `[` in a flow sequence). Currently propagates as an unhandled
   exception → Phoenix renders a 500.

2. **Typst compile errors** — NIF returns `:compile_error` (not a binary).
   `PdfController` now returns a 500 text response, but the browser iframe in
   `WorksheetLive` just shows a blank/broken frame with no explanation.

## Goals

- The UI should never silently barf. Every error state should show a clear,
  actionable message to the user.
- Errors should be categorized (parse error, render error, etc.) with enough
  context to locate the problem (file path, line number if available).
- The worksheet viewer (`WorksheetLive`) should display error overlays inline
  rather than broken iframes.

## Error categories to handle

| Source | Error type | Current behavior |
|--------|------------|-----------------|
| `from_yaml_file` | `YamlElixir.ParsingError` | raises → 500 |
| `from_yaml_file` | missing required fields | raises → 500 |
| `PdfWorker.render` | `:compile_error` from NIF | 500 text response |
| `PdfWorker.render` | any other non-binary | 500 text response |

## Rough design directions (to be decided)

- `Doc.Builder.from_yaml_file/2` returns `{:ok, doc}` / `{:error, reason}`
  instead of raising. Callers (`PdfController`, `ImportWatcher`) handle both.
- `PdfController.show/2` returns structured JSON or a custom content-type for
  errors (e.g. `application/vnd.sheetwork.error+json`) so the iframe or JS
  can detect and display them.
- `WorksheetLive` detects error responses in the iframe (or switches from
  iframe to a LiveView-controlled render area) and shows an error banner with
  the message and file/line if available.
- Consider a structured error envelope for all internal error paths so the UI
  has a stable format to pattern-match against regardless of error source.

## Related

- Typst has no warn-and-continue; compile errors are all-or-nothing.
  See decision in previous session: `assert_no_wrapping` removed; wrapping
  silently ignored in favor of not crashing renders.
- Typst diagnostics (line, message) are currently logged via `eprintln!` in
  the NIF. These could be captured and returned alongside `:compile_error` as
  structured data.
