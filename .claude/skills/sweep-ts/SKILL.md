# /sweep-ts — TypeScript Best Practices Sweep

Audit the sheetwork frontend for best practice violations, then spawn parallel
worktree agents to fix each category. The user will review and merge branches
manually.

Do not ask for confirmation at any point. Run all phases to completion
autonomously.

All commands below are run from the `assets/` directory.

---

## Phase 1: Audit

Run all checks and collect violations. Do not fix anything yet.

### 1a — TypeScript strict type errors

Run `cd assets && npm run typecheck 2>&1`. Record the total error count and
group by file. Note which errors are type-assertion mistakes vs. missing null
checks vs. third-party `.d.ts` mismatches (phoenix channel types are known to
be loose).

### 1b — Biome lint (non-a11y)

Run `cd assets && npm run lint 2>&1`. Capture the full output. Group violations
by rule category, excluding `lint/a11y/*` (tracked separately):
- `lint/style/*` — stylistic issues
- `lint/correctness/*` — potential bugs (exhaustive deps, etc.)
- `lint/suspicious/*` — suspicious patterns

### 1c — Accessibility lint

From the `npm run lint` output, extract all `lint/a11y/*` violations. List by
file, line, and rule name.

### 1d — Biome format

Run `cd assets && npm run format 2>&1`. Count diagnostic blocks labelled
`format ━━━`. List the files that need reformatting. Note: the codebase
currently uses single quotes; the format sweep will convert them to double
quotes per `biome.json`.

### 1e — Test coverage gaps

Grep `assets/src/lib/*.ts` and `assets/src/api/*.ts` for files with no
corresponding `*.test.ts` sibling. Flag any logic-bearing file (not a pure
type definition) that lacks tests. Run `cd assets && npm test 2>&1` and record
whether all existing tests pass.

---

## Phase 2: Report

Print a structured report with file paths, line numbers, and rule names.

```
## TS Sweep Report
=================================================

### 1. TypeScript Type Errors          N errors  [baseline: 10]
<group by file, list error codes and brief description>

### 2. Biome Lint (non-a11y)           N issues  [baseline: 9]
- lint/style/*:       N  <list file:line>
- lint/correctness/*: N  <list file:line>
- lint/suspicious/*:  N  <list file:line>

### 3. Accessibility Lint              N issues  [baseline: 10]
<rule + file:line for each>

### 4. Formatting                      N files need reformatting
<list file paths>

### 5. Test Coverage Gaps
- Logic files missing tests: <list>
- Existing tests: PASS / FAIL

=================================================
Categories with violations: <list numbers>
```

---

## Phase 3: Spawn Fix Agents

For every category that has violations, spawn a subagent with
`isolation: "worktree"`. Agents may run **in parallel** — there is no shared
database and `npm test` runs entirely in-process.

Name branches: `sweep/ts-types`, `sweep/ts-lint`, `sweep/ts-a11y`,
`sweep/ts-format`.

Pass each agent the full violation list from Phase 2 plus the instructions
below. Each agent must:
- Fix only its assigned category — do not touch unrelated code
- Run `cd assets && npm test` before committing; if tests fail, skip the
  offending file and note it
- Commit with message: `sweep: fix ts-<category> violations`

### Agent instructions by category:

**1. Type Errors (`sweep/ts-types`)**

Fix every `tsc --noEmit` error. Common patterns in this codebase:

- `planner_channel.ts`: The phoenix `Channel` callback types disagree with the
  `.d.ts`. Use a cast at the callback boundary:
  `channel.on('week_updated', (payload) => { const { week } = payload as { week: Week }; ... })`.
  Do NOT widen to `any`.
- `AgendaPage.tsx`: Guard the possibly-undefined `week` with an early return:
  `if (!week) return null`.
- `WeekOverviewPage.tsx`: The `as WeekSlot` cast fails because `container_id`
  is missing from the literal object. Either add the field or cast via
  `unknown` if the partial is intentional.

Run `cd assets && npm run typecheck` to verify zero errors.

**2. Biome Lint — non-a11y (`sweep/ts-lint`)**

First run `cd assets && npm run lint:fix` to auto-apply safe fixes (`useImportType`,
`noGlobalIsNan` → `Number.isNan`, etc.). Then manually fix what remains:

- `noNonNullAssertion`: replace `x!` with a null check or early throw with a
  descriptive message.
- `noArrayIndexKey`: use a stable key derived from the row data instead of
  array index.
- `useExhaustiveDependencies`: add the missing dep to the array, or suppress
  with a comment explaining why it is intentionally omitted.

Run `cd assets && npm run lint` to verify only a11y violations remain (those
are handled by a separate agent). Run `npm test`.

**3. Accessibility (`sweep/ts-a11y`)**

Small, mechanical JSX changes:

- `useButtonType`: add `type="button"` to every `<button>` missing an explicit
  type attribute.
- `noStaticElementInteractions` + `useKeyWithClickEvents`: for `<div>`/`<span>`
  elements with `onClick`, either convert to `<button>` with appropriate
  styling, or add `role="button"` and a corresponding
  `onKeyDown={e => e.key === 'Enter' && handler()}`.
  - Overlay/backdrop divs: prefer `role="button"` + `onKeyDown`.
  - Card/interactive divs: prefer converting to `<button>`.

Run `cd assets && npm run lint` after changes to confirm a11y violations are
gone. Run `npm test`.

**4. Formatting (`sweep/ts-format`)**

Purely mechanical. Run:

```
cd assets && npm run format:fix
```

This applies 2-space indentation, double quotes, and organises imports across
all source files in a single pass. Do not manually edit anything — just run
the command and commit the result.

Run `cd assets && npm run format` after to confirm zero format violations.
Run `npm test`.

---

## Phase 4: Report Branches

After all agents complete, print:

```
## TS Branches ready for review
=================================================
<for each completed branch:>
  sweep/<category>   — N files changed, N insertions, N deletions
  Review: git diff main...sweep/<category>
  Merge:  git merge sweep/<category>

<for each skipped file:>
  ⚠ sweep/<category>: skipped <file> — tests failed
=================================================
```
