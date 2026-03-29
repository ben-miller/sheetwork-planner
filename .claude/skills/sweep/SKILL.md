# /sweep — Best Practices Sweep

Audit the sheetwork codebase for best practice violations, then spawn parallel worktree agents to fix each category. The user will review and merge branches manually.

Do not ask for confirmation at any point. Run all phases to completion autonomously.

---

## Phase 1: Audit

Run all checks and collect violations. Do not fix anything yet.

### 1a — Static analysis
Run `mix credo --all` and capture the output. Note the total issue count and any high-priority (`↑`) issues.

### 1b — Compilation
Run `mix compile --warnings-as-errors 2>&1`. Note any warnings.

### 1c — Architecture purity
Grep for `Repo` and `Ecto.Query` in these files — they must NOT appear there:
- `lib/sheetwork/scheduling.ex`
- `lib/sheetwork/doc/builder.ex`
- `lib/sheetwork/doc/tags.ex`
- `lib/sheetwork/doc.ex`

### 1d — Documentation coverage
For every `.ex` file in `lib/sheetwork/` and `lib/sheetwork_web/` (excluding `lib/sheetwork/schema/`), check whether `@moduledoc` is present. Also check for public functions (`def `, not `defp`) missing `@doc`.

### 1e — Testing discipline
Run `git log --oneline -20`. For each commit whose message contains "fix", "bug", "regression", "dumb", or "broken", run `git show --stat <sha>` and check whether any `test/` file was modified. Flag commits where no test file changed.

For any commit that touched `lib/sheetwork/doc/`, `lib/sheetwork/importer.ex`, or `lib/sheetwork/pdf.ex`, check whether `test/sheetwork/pdf_render_test.exs` was also modified. Flag if not.

### 1f — Test health
Grep `test/` for `@tag :skip`, `@moduletag :skip`, and `assert true`.

### 1g — Error handling
Read `lib/sheetwork/importer.ex`, `lib/sheetwork/template_routines/yaml_codec.ex`, and `lib/sheetwork_web/channels/planner_channel.ex`. Check whether public functions that can fail return `{:ok, val}` / `{:error, reason}` tuples and use `with` for sequential fallible steps. Flag any that raise instead.

---

## Phase 2: Report

Print a structured report. Be specific — include file paths, line numbers, function names.

```
## Sweep Report
=================================================

### 1. Static Analysis (Credo)        N issues  [baseline: 51]
<list high-priority (↑) issues regardless of location>
<list any issues in files modified in the last 20 commits>

### 2. Compilation Warnings           N warnings
<list>

### 3. Architecture Purity            ✓ clean / ✗ N violations
<list any Repo/Ecto.Query found in pure modules>

### 4. Documentation                  N gaps
- N modules missing @moduledoc: <list>
- N public functions missing @doc: <list top offenders, max 20>

### 5. Testing Discipline             N gaps
- Bug-fix commits with no test changes: <list sha + subject>
- Render-path changes with no PdfRenderTest update: <list>

### 6. Test Health                    ✓ clean / ✗ N issues
<list skip tags and assert true locations>

### 7. Error Handling                 ✓ clean / ✗ N issues
<list functions that raise instead of returning tuples>

=================================================
Categories with violations: <list numbers>
```

---

## Phase 3: Spawn Fix Agents

For every category that has violations, spawn a subagent with `isolation: "worktree"`. Launch agents **sequentially** (one at a time, wait for each to complete before starting the next) to avoid concurrent `mix test` runs colliding on the shared test database. Do not wait for user input between categories.

Name branches: `sweep/<category>` e.g. `sweep/credo`, `sweep/docs`, `sweep/tests`, `sweep/test-health`, `sweep/error-handling`.

Pass each agent the full list of specific violations to fix from Phase 2, plus the instructions below for its category. Each agent must:
- Fix only its assigned category — do not touch unrelated code
- Run `mix test` before committing; if tests fail, skip the offending file and note it
- Commit with message: `sweep: fix <category> violations`

### Agent instructions by category:

**1. Static Analysis (`sweep/credo`)**
Fix Credo violations in the flagged files. Run `mix credo --all` to verify improvement. Prefer fixing the code over suppressing with `# credo:disable-for-next-line`. Common fixes: replace `Enum.map |> Enum.join` with `Enum.map_join`, flip negated if/else, replace single-clause `with` with `case`.

**2. Compilation (`sweep/compile`)**
Fix any compiler warnings. Common causes: unused variables (prefix with `_`), deprecated function calls, missing clauses.

**3. Architecture Purity (`sweep/purity`)**
Remove any `Repo` or `Ecto.Query` calls from pure modules. Move DB access to the appropriate boundary (`Importer`, `Builder.from_week/1`, or a controller). Do not change function signatures if it would break callers — flag the issue in a code comment instead and note it in the commit message.

**4. Documentation (`sweep/docs`)**
Add `@moduledoc` to modules missing it. Add `@doc` to public functions missing it. Keep docs concise — one sentence describing what the function does is enough. Schema files (`lib/sheetwork/schema/`) are exempt.

**5. Testing Discipline (`sweep/tests`)**
For each flagged bug-fix commit, write a regression test that would have caught the bug. Follow the existing `make_X` helper pattern in the relevant test file. For render-path changes missing a `PdfRenderTest` case, add one that exercises the changed behavior.

**6. Test Health (`sweep/test-health`)**
Remove `@tag :skip` / `@moduletag :skip` if the underlying issue is fixed; otherwise replace with a comment explaining why the test is disabled and open a TODO. Replace `assert true` with a meaningful assertion or delete the test if it's genuinely untestable.

**7. Error Handling (`sweep/error-handling`)**
Refactor flagged functions to return `{:ok, val}` / `{:error, reason}`. Use `with` for sequential fallible steps. Update callers if needed — check with `grep` before changing a function signature.

---

## Phase 4: Report Branches

After all agents complete, print:

```
## Branches ready for review
=================================================
<for each completed branch:>
  sweep/<category>   — N files changed, N insertions, N deletions
  Review: git diff main...sweep/<category>
  Merge:  git merge sweep/<category>

<for each skipped file (test failures):>
  ⚠ sweep/<category>: skipped <file> — tests failed
=================================================
```
