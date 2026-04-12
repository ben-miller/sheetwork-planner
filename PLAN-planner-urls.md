# Plan: Planner URL Restructure ✓ COMPLETE

## Goal

Make the URL the single source of truth for what the planner displays.
The view type and window-start date are both encoded in the URL path,
eliminating `windowStart()` and localStorage view state.

## New URL scheme

```
/planner/dense/:year/:month/:day         rolling 7-day window
/planner/7days/:year/:month/:day         rolling 7-day window (classic title)
/planner/5days/:year/:month/:day         rolling 5-day window
/planner/week/:year/:month/:day          full Mon–Sun week (classic columns)
/planner/week/:year/:month/:day/agenda
/planner/week/:year/:month/:day/worksheet
/planner/week/:year/:month/:day/template
/planner/week/:year/:month/:day/admin
/planner/month/:year/:month              (stub — future)
/planner/year/:year                      (stub — future)
```

`/` redirects to `/planner/dense/:year/:month/:day` using today's date.

No backward-compat redirects for old `/week/:startDate/*` URLs.

## What changes

### 1. `App.tsx` — router

- Replace all `/week/:startDate/*` routes with the new `/planner/...` routes above.
- `CurrentWeekRedirect` → `TodayRedirect`: redirects to dense view at today's date.
- `PlannerRoute` wrapper: keep the "instances alive" pattern, keyed by
  `view/year/month/day` string instead of DB `startDate`.

### 2. `WeekLayout.tsx`

- Read `view`, `year`, `month`, `day` from URL params.
- Reconstruct ISO date: `YYYY-MM-DD`.
- ◄/► nav:
  - `week` view: jump to prev/next Monday (look up sorted DB week list as today).
  - `dense` / `7days`: ±7 days.
  - `5days`: ±5 days.
- Sub-tab links use the new URL format.
- Title link ("home") → today's dense URL.

### 3. `WeekColumnsPage.tsx`

- Read `view` and ISO date from URL params (not `startDate` param, not localStorage).
- Pass `activeViewId = view` directly — no localStorage read/write for view.
- Derive DB week start from window-start date: `mondayOf(windowStartDate)`.
- Load that DB week (and next, if the 7-day window crosses the boundary).

### 4. `plannerViews.tsx`

- Delete `windowStart()` entirely.
- Views receive the window-start date directly (already the URL date).
- `getLayoutProps` / `getDateRange` / `render` use it as-is.
- `mondayOf` and `nextMondayWithinDays` stay (still needed for nav and 5-day separator logic).
- `overrideTitleTarget` for the title link: today's dense URL date segments.

## Data flow after the change

```
URL /planner/dense/2026/4/12
  → windowStart = "2026-04-12"
  → dbWeekStart = mondayOf("2026-04-12") = "2026-04-07"
  → fetchWeek("2026-04-07")           (primary)
  → fetchWeek("2026-04-14")           (next, if window crosses boundary)
  → render cols filtered to [Apr 12 … Apr 18]
```

## What is removed

- `windowStart()` function
- localStorage `"planner-view"` key
- `onViewChange` / `activeViewIdProp` plumbing in `WeekColumnsPage`
- All `/week/:startDate/*` routes
