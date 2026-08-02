# Claude Directives (sheetwork)

## Commit messages

Conventional Commits style: `type(scope): lowercase description` (e.g. `fix: move next-week column to after Sunday`). Commits with no type prefix are plain sentences and capitalized normally (e.g. `PM docs`).

## DnD Debug Logging

Controlled via Admin → Settings → Frontend Logging (Off / Normal / Verbose). Writes to `tmp/fe_debug.log` and the Phoenix terminal.

Two log levels:

- **Normal** (`console.log/warn/error` + uncaught exceptions → both terminal and file): drag start, card roster, final drop result, error cases.
- **Verbose** (file only, tagged `[v]`): every `onDragOver` geometry calculation and gap commit.

**Always grep into the file — never read it whole.**

Common queries:
```bash
# Overview: normal logs only (strip verbose noise)
grep -v "\[v\]" tmp/fe_debug.log

# All logs for a specific drag
grep -A 30 "drag start.*CardName" tmp/fe_debug.log

# Verbose detail for a specific drag (only useful with ?debug=verbose)
grep -A 80 "drag start.*CardName" tmp/fe_debug.log

# Just the drop results from a session
grep "^.*drop:" tmp/fe_debug.log
```

Only pull verbose logs when you've already isolated which drag is wrong and need to see the exact gap sequence.
