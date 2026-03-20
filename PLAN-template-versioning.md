# Plan: Template Versioning / Day Snapshotting

## Problem

Every day (past, present, future) currently renders using the *live* routine template. Editing the template retroactively changes how past days look. Past days should be frozen: they always render using whatever template was in effect when that day occurred.

## Approach

Store a history of template snapshots, each with a `valid_from` date. When rendering a day, use the most recent snapshot whose `valid_from <= day.date`. On every template mutation, upsert a snapshot for today.

---

## 1. DB Schema — New Table

```
routine_template_snapshots
  id           bigserial PK
  valid_from   date NOT NULL
  snapshot     jsonb NOT NULL   -- ordered list of serialized routines
  inserted_at  utc_datetime
  updated_at   utc_datetime

UNIQUE INDEX on valid_from
```

`snapshot` is a JSON array of serialized routine tasks (same shape as `serialize_routine/2` output in the controller). Snapshots are immutable records — linking to live task rows would make past renders change as tasks are edited, defeating the purpose.

**Migration:** create table, then seed the initial snapshot from the current live template.

---

## 2. `valid_from` Semantics

- A snapshot with `valid_from = D` means "this is the template as it stood at the start of day D"
- Lookup: `SELECT ... WHERE valid_from <= day.date ORDER BY valid_from DESC LIMIT 1`
- If no snapshot exists for a past day, fall back to `TemplateRoutines.load()` (backward compatibility for weeks before this feature)

---

## 3. New Files (Elixir)

### `lib/sheetwork/schema/routine_template_snapshot.ex`

```elixir
schema "routine_template_snapshots" do
  field :valid_from, :date
  field :snapshot, {:array, :map}
  timestamps(type: :utc_datetime)
end
```

### `lib/sheetwork/template_routines/snapshots.ex`

```elixir
# Load snapshot effective on date (most recent valid_from <= date)
def load_for_date(%Date{} = date) :: [%Routine{}]

# Upsert today's snapshot from the live template.
# If valid_from = today already exists, replace it.
# Otherwise insert. Called after every template mutation.
def upsert_today_snapshot() :: {:ok, snapshot} | {:error, reason}
```

`upsert_today_snapshot/0`:
```elixir
def upsert_today_snapshot do
  today = Date.utc_today()
  routines_json = TemplateRoutines.load() |> serialize_for_snapshot()
  %RoutineTemplateSnapshot{}
  |> changeset(%{valid_from: today, snapshot: routines_json})
  |> Repo.insert(
    on_conflict: [set: [snapshot: routines_json, updated_at: DateTime.utc_now()]],
    conflict_target: :valid_from
  )
end
```

---

## 4. `TemplateRoutines` Changes

Add `load_for_date/1` to `lib/sheetwork/template_routines.ex`:

```elixir
def load_for_date(%Date{} = date) do
  if Date.compare(date, Date.utc_today()) == :lt do
    Snapshots.load_for_date(date)   # past: use snapshot
  else
    load()                          # today / future: use live template
  end
end
```

Keep `load/0` unchanged (used for writing new snapshots and the template API).

---

## 5. WeekSerializer and Doc.Builder Changes

Both currently call `TemplateRoutines.load()` once and apply the same template to all 7 days. Change to per-day lookup.

**WeekSerializer** — replace `normalize_week(week, template_routines)` with `normalize_week_with_dates(week)`:

```elixir
defp normalize_week_with_dates(week) do
  cache = %{}
  {days, _cache} = Enum.map_reduce(week.days, cache, fn day, cache ->
    routines =
      if has_db_routines?(day) do
        Enum.map(day.schedule.routines, &with_root_tasks/1)
      else
        {template, cache} = cached_load_for_date(day.date, cache)
        template
      end
    ...
  end)
  ...
end

defp cached_load_for_date(date, cache) do
  case Map.fetch(cache, date) do
    {:ok, routines} -> {routines, cache}
    :error ->
      routines = TemplateRoutines.load_for_date(date)
      {routines, Map.put(cache, date, routines)}
  end
end
```

The cache avoids hitting the DB twice for days that share a snapshot (which is typical — Mon–Sun of the same week usually share one snapshot).

**Doc.Builder** — same pattern as WeekSerializer; `normalize_week/2` becomes `normalize_week_with_dates/1`.

---

## 6. Template Controller — Auto-Snapshot

Add `Snapshots.upsert_today_snapshot()` call at every mutation in `TemplateRoutineController`:

- `create/2` — after `Repo.insert()`
- `update/2` — after `apply_routine_update/2` succeeds
- `delete/2` — after `delete_routine_task/1` succeeds
- `reposition/2` — after `TaskMover.move_and_reorder/3` succeeds

---

## 7. New API Endpoint — Snapshot Query

For the template tab's past columns, the frontend needs to fetch historical routine order.

```
GET /api/template/snapshots?dates[]=2026-03-18&dates[]=2026-03-19
```

Returns:
```json
{
  "2026-03-18": [ { "id": 42, "name": "Morning", ... }, ... ],
  "2026-03-19": [ ... ]
}
```

Add to `TemplateRoutineController`:

```elixir
def snapshots(conn, %{"dates" => dates}) when is_list(dates) do
  result = Map.new(dates, fn date_str ->
    date = Date.from_iso8601!(date_str)
    routines = TemplateRoutines.load_for_date(date) |> Enum.map(&serialize_routine_from_struct/1)
    {date_str, routines}
  end)
  json(conn, result)
end
```

Add route: `get "/template/snapshots", TemplateRoutineController, :snapshots`

---

## 8. Shared Past-Day Visual Component

**WeekColumnsPage** has inline `isPast` / `isToday` / `dim` logic inside the `Column` component. This must be extracted and shared across all three tabs (planner, agenda, template).

**New file: `assets/src/components/WeekDayColumn.tsx`**

```tsx
export function useDayStatus(dateStr: string | undefined) {
  const today = new Date().toLocaleDateString('en-CA')
  return {
    isPast: !!dateStr && dateStr < today,
    isToday: dateStr === today,
  }
}

export function WeekDayColumn({
  header, subHeader, date, onLabelClick, children
}: {
  header: string
  subHeader?: string
  date?: string
  onLabelClick?: () => void
  children: ReactNode
}) {
  const { isPast, isToday } = useDayStatus(date)
  return (
    <div className={`group relative flex flex-col border rounded-lg flex-1 min-w-0
      ${isToday ? 'border-base-content/40' : 'border-base-300'}
      ${isPast ? 'opacity-40' : ''}`}>
      <div className={`flex items-center gap-2 px-3 py-2 border-b shrink-0
        ${isToday ? 'border-base-content/40' : 'border-base-300'}`}>
        <span
          className={`font-libertinus-sans font-bold text-base flex-1 flex items-baseline
            ${onLabelClick && !isPast ? 'cursor-pointer hover:text-base-content/70' : ''}`}
          onClick={isPast ? undefined : onLabelClick}
        >
          <span className="flex-1 text-center">{header}</span>
          {subHeader && <span className="text-xs font-normal text-base-content/35">{subHeader}</span>}
        </span>
      </div>
      <div className="flex-1 overflow-y-auto no-scrollbar p-2">
        {children}
      </div>
    </div>
  )
}
```

**Consumers updated:**
- `WeekColumnsPage.tsx` — replace inline `Column` dim logic
- `TemplatePage.tsx` — replace `DayColumn` with `WeekDayColumn`
- `AgendaPage.tsx` — replace `DayColumn` with `WeekDayColumn`
- `DayColumn.tsx` — keep for non-date columns (no date semantics)

---

## 9. Template Tab — Past Columns Show Historical Order

Past day columns don't have drag handles and don't receive drops. They show routines in the order from the appropriate snapshot.

```tsx
// In TemplatePage:
const today = new Date().toLocaleDateString('en-CA')
const pastDates = days.filter(d => d.date < today).map(d => d.date)

const { data: snapshots = {} } = useQuery({
  queryKey: ['template-snapshots', pastDates],
  queryFn: () => fetchTemplateSnapshots(pastDates),
  enabled: pastDates.length > 0,
})

// In column render:
const { isPast } = useDayStatus(day?.date)
const columnRoutines = isPast
  ? (snapshots[day.date] ?? orderedRoutines)
  : orderedRoutines

// Past columns: static list, no SortableContext, no drag handles
// Present/future columns: full SortableContext as now
```

---

## Files Modified / Created

| File | Change |
|------|--------|
| `priv/repo/migrations/TIMESTAMP_add_routine_template_snapshots.exs` | New — create table + seed initial snapshot |
| `lib/sheetwork/schema/routine_template_snapshot.ex` | New schema |
| `lib/sheetwork/template_routines/snapshots.ex` | New — `load_for_date/1`, `upsert_today_snapshot/0` |
| `lib/sheetwork/template_routines.ex` | Add `load_for_date/1` |
| `lib/sheetwork/doc/builder.ex` | Per-day template lookup in `normalize_week` |
| `lib/sheetwork_web/week_serializer.ex` | Per-day template lookup in `normalize_week` + date cache |
| `lib/sheetwork_web/controllers/api/template_routine_controller.ex` | `upsert_today_snapshot()` in all mutations; add `snapshots/2` action |
| `lib/sheetwork_web/router.ex` | Add `GET /api/template/snapshots` route |
| `assets/src/components/WeekDayColumn.tsx` | New — shared column with `useDayStatus` |
| `assets/src/components/DayColumn.tsx` | Unchanged (non-date columns) |
| `assets/src/pages/WeekColumnsPage.tsx` | Replace inline dim logic with `WeekDayColumn` |
| `assets/src/pages/AgendaPage.tsx` | Replace `DayColumn` with `WeekDayColumn` |
| `assets/src/pages/TemplatePage.tsx` | `WeekDayColumn`; past-column static snapshot rendering |
| `assets/src/api/template.ts` | Add `fetchTemplateSnapshots(dates)` |

## Tests

| File | What to test |
|------|-------------|
| `test/sheetwork/template_routines/snapshots_test.exs` | `upsert_today_snapshot/0` upsert semantics; `load_for_date/1` past/present/future/no-snapshot fallback |
| `test/sheetwork_web/week_serializer_test.exs` | Past days use snapshot routines; present days use live |
| `test/sheetwork_web/controllers/template_routine_controller_test.exs` | Mutations create/update snapshot; `GET /snapshots` returns correct data |
| `test/sheetwork_web/pdf_render_test.exs` | Render integration — week with mixed past/present days |
