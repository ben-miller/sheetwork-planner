# Plan: Sanitize Repo for Public GitHub Release

Sheetwork will be published as a public portfolio project. This plan covers everything
that needs to change before `gh repo edit --visibility public`.

---

## Priority 1 — Security (must fix before going public)

### 1a. Replace hardcoded `secret_key_base` values

Both `config/dev.exs` and `config/test.exs` contain committed secret key bases.
These are low-severity (dev/test only, not production secrets), but they are bad
practice and will trigger automated scanning alerts.

**config/dev.exs** line 16:
```elixir
# Before
secret_key_base: "QrUNnnOUvEYYCB8wkuUTMkhqRVQ/OTnRK6Ok0P7jeOoFFcV+cVHzOd1LGLgYDcvZ",

# After
secret_key_base: System.get_env("SECRET_KEY_BASE") ||
  raise("missing SECRET_KEY_BASE env var — run: mix phx.gen.secret"),
```

**config/test.exs** line 10: same treatment, or generate inline with a fixed
deterministic value (acceptable for test since test keys are never sensitive):
```elixir
secret_key_base: String.duplicate("test_secret_key_base_DO_NOT_USE_", 2),
```

---

## Priority 2 — Personal identifiers (fix before going public)

### 2a. README.md — replace `bmiller` paths and launchd label

Lines containing `/Users/bmiller/` and `com.bmiller.sheetwork` should use
generic placeholders so the README reads as documentation, not a personal config dump.

Replacements:
- `/Users/bmiller/web/sheetwork` → `~/web/sheetwork` (or `$HOME/web/sheetwork`)
- `/Users/bmiller/web/sheetwork/scripts/...` → `~/web/sheetwork/scripts/...`
- `com.bmiller.sheetwork` → `com.<username>.sheetwork` (with a note to substitute)
- `DATABASE_URL=ecto://bmiller@localhost/sheetwork_prod` → `DATABASE_URL=ecto://<username>@localhost/sheetwork_prod`
- `launchctl load ~/Library/LaunchAgents/com.bmiller.sheetwork.plist` → use the generic label

### 2b. scripts/deploy-local-macos.sh — `LAUNCHD_LABEL`

Line 23: `LAUNCHD_LABEL="com.bmiller.sheetwork"` is hardcoded.

**Option A** (simplest): make it an env var with a clear comment:
```bash
# Set this to match your launchd agent label (see README for setup)
LAUNCHD_LABEL="${LAUNCHD_LABEL:-com.$(whoami).sheetwork}"
```

**Option B**: derive from `$(whoami)` automatically (same result, less friction).

Option B is recommended — zero manual config required for most setups.

### 2c. docs/launchagents/dev.portree.proxy.plist — hardcoded path

Line 14: `<string>/Users/bmiller/src/projects/sheetwork</string>` is a personal path.

This file is a local dev convenience tool (portree proxy), not something users run.
Options:
- Replace the path with `$HOME/...` and add a comment that this file needs editing
  before use, or
- Move it to `docs/examples/` with a `.example` suffix to signal it's a template

Recommended: rename to `dev.portree.proxy.plist.example` and add a comment block
at the top explaining users must edit the paths.

---

## Priority 3 — Documentation polish (nice to have before going public)

### 3a. Add `.env.example`

Create `config/.env.example` (or `.env.example` at repo root) listing every env
var the app reads, with placeholder values and a comment for each:

```bash
# Required for production
DATABASE_URL=ecto://username@localhost/sheetwork_prod
SECRET_KEY_BASE=  # generate with: mix phx.gen.secret
PHX_HOST=your-domain.com

# Optional — Cloudflare Tunnel for remote access
# CLOUDFLARE_TUNNEL_TOKEN=...

# Path to worksheets YAML repo (defaults to ../worksheets relative to app root)
# WORKSHEETS_PATH=/path/to/worksheets
```

### 3b. README — add "Getting Started" section

Brief setup steps for a new contributor (not a production deploy). Right now the
README is deployment-focused. Add a short section above the deploy docs:

```
## Development setup

1. `mix deps.get && mix ecto.setup`
2. `mix phx.server`
3. Visit http://localhost:4000

Requires Elixir 1.16+, PostgreSQL, and Typst (for PDF rendering).
```

---

## Implementation order

1. Fix `secret_key_base` in dev.exs and test.exs (15 min)
2. Sanitize README.md (20 min)
3. Fix deploy script LAUNCHD_LABEL (5 min)
4. Rename portree plist to `.example` (5 min)
5. Add `.env.example` (15 min)
6. Optional: add Getting Started section to README
7. Run `git grep bmiller` and `git grep /Users/` to catch any remaining leaks
8. `gh repo edit --visibility public`

---

## Out of scope

- Making the worksheets repo public (it contains personal scheduling data — keep private)
- Removing git history that may contain old secrets (the current commits don't appear to
  have any production secrets; dev/test keys are low risk but worth rotating anyway)
- Adding a LICENSE file (decide: MIT, Apache 2, or none before going public)
