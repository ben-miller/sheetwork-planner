# Plan: Virtual Weeks

## Goal

Eliminate manual week creation. Weeks are virtual by default — no DB records until
needed. The planner always works, even for dates that have never been visited.

## Rules

- **Any week not in DB**: materialized lazily on first `fetchWeek` call (past,
  present, or future). Once materialized, it behaves exactly like a hand-created week.
- **Virtual struct**: returned only as a fallback if the date is not a Monday
  (safety net — the frontend always passes Mondays).
- **`tags_customized` flag** on `Day`: `false` = following current defaults,
  `true` = frozen user snapshot. Set to `true` on any `update_day_tags` call.
  Reset to `false` (and re-apply defaults) via `reset_day_tags`.

## Data flow

```
GET /api/weeks/2026-04-07
  not in DB → WeekFactory.create("2026-04-07") → WeekSerializer.load_week(...)
  in DB     → WeekSerializer.load_week("2026-04-07")
  non-Monday date (safety) → WeekFactory.virtual_week("2026-04-07")
```

## Backend steps

1. **Migration** — add `tags_customized boolean NOT NULL DEFAULT false` to `days`
2. **Day schema** — add `field :tags_customized, :boolean, default: false`
3. **WeekFactory.virtual_week/1** — build `%Week{}` + `%Day{}` structs from
   `DefaultDayTag` / `SlotTrack` without DB writes
4. **WeekController.show/2** — resolve_week/1 helper: materialize or virtual
5. **PlannerChannel.update_day_tags** — set `tags_customized: true` on the day
6. **PlannerChannel.reset_day_tags** — re-apply defaults, set `tags_customized: false`
7. **WeekSerializer.day_json** — include `tags_customized` field

## Frontend steps

1. **WeekLayout** — replace `fetchWeeks` query with arithmetic prev/next/end_date
2. **WeekColumnsPage** — replace `allWeeks` query with `nextStartDate = addDays(dbWeekStart, 7)`
3. **DayTagsModal** — add `tagsCustomized` prop + "Reset to defaults" button
4. **AdminPage** — remove "Create Week" section

## Virtual day constraints

Virtual days have `id: nil` and `containerId: nil`. Existing frontend guards prevent
mutations on them:
- Tag modal: `onLabelClick` only set when `col.dayId !== null`
- Add task: `if (containerId)` guard skips channel push for nil containers

Future enhancement: materialize-on-mutation if needed.
