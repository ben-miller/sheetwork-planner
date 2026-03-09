# Plan: Admin Page, Week Management, Default Tags, Day Tag Editing

## Implementation Order

1. Migration + `DefaultDayTag` schema
2. Extract `TagPicker` to `components/TagPicker.tsx`
3. `Sheetwork.WeekFactory.create/1`
4. `POST /api/weeks` + `GET/PUT /api/config/default_day_tags`
5. `AdminPage` — single page at `/planner/admin` with week list + create form + default tags editor
6. `"update_day_tags"` channel event + day tag modal in `WeekColumnsPage`

---

## 1. `default_day_tags` table

Migration: no primary key, no timestamps, unique on `(day_of_week, tag_name)`.

Schema: `Sheetwork.Schema.DefaultDayTag` — `day_of_week :integer`, `tag_name :string`, `@primary_key false`.

---

## 2. Extract `TagPicker`

Move inline `TagPicker` from `WeekColumnsPage.tsx` to `assets/src/components/TagPicker.tsx`. Import in `WeekColumnsPage.tsx` and `AdminPage.tsx`.

---

## 3. `Sheetwork.WeekFactory.create/1`

New module `lib/sheetwork/week_factory.ex`.

```elixir
def create(%Date{} = start_date)
```

- Validates `start_date` is a Monday
- Reads base YAML + `slots.yml` from app config worksheets_path
- Synthesizes `week_date_range` from `start_date`
- Delegates to `Importer` internals for `build_week_struct/1` and `persist_week/1`
- Overlays `default_day_tags` from DB onto each day's tags before persisting

Private helpers:
- `load_base_data(root_dir, start_date)` — reads + merges base YAML, injects date range
- `load_default_day_tags/0` → `%{1 => ["tag-a"], 3 => ["class"]}`

---

## 4. Backend

### `POST /api/weeks`
`WeekController.create/2` — calls `WeekFactory.create/1`, returns `{week: {start_date, end_date}}`.

### `GET/PUT /api/default-day-tags`
`lib/sheetwork_web/controllers/api/config_controller.ex`

```
GET → { default_day_tags: { "1": [...], "2": [...], ... } }
PUT   body: { default_day_tags: { "1": [...], ... } }  — full replace
```

Router additions:
```elixir
post "/weeks", WeekController, :create
get  "/default-day-tags", ConfigController, :show
put  "/default-day-tags", ConfigController, :update
```

---

## 5. Admin Page

Single React page `assets/src/pages/AdminPage.tsx` at `/planner/admin`.

Two sections:

**Weeks**
- List of all weeks (reuse `fetchWeeks`), each linking to its planner view
- "Create Week" inline form — date picker pre-filled to next Monday
- Calls `createWeek(startDate)` → on success: invalidate `['weeks']`

**Default Day Tags**
- Mon–Sun rows, each with `TagPicker`
- Fetches `GET /api/default-day-tags`
- Auto-saves on change (debounced 500ms) via `PUT /api/default-day-tags`

API: `assets/src/api/config.ts` — `fetchDefaultDayTags()`, `saveDefaultDayTags(tags)`.

---

## 6. Day Tag Editing Modal

### Backend
New channel event `"update_day_tags"` in `PlannerChannel`:

```
payload: { day_id: integer, tags: ["class", "night-out"] }
```

Full replace: delete `day_tags` rows for day, upsert tags, re-insert.
After mutation: `broadcast_and_reply` → broadcasts `week_updated` + `worksheets:changed` → PDF live-updates.

### Frontend
- `DayTagModal` component using `TagPicker`
- Click day column header → opens modal
- Day DB id already in `Day.id` from API response
- On save: push `"update_day_tags"` via `pushRef.current`

---

## Critical Files

| File | Change |
|---|---|
| `lib/sheetwork/week_factory.ex` | New — `create/1` |
| `lib/sheetwork_web/router.ex` | Add week + config routes |
| `lib/sheetwork_web/controllers/api/week_controller.ex` | Add `create/2` |
| `lib/sheetwork_web/controllers/api/config_controller.ex` | New |
| `lib/sheetwork_web/channels/planner_channel.ex` | Add `"update_day_tags"` event |
| `assets/src/components/TagPicker.tsx` | Extracted from WeekColumnsPage |
| `assets/src/pages/AdminPage.tsx` | New |
| `assets/src/api/config.ts` | New |
| `assets/src/pages/WeekColumnsPage.tsx` | Day tag modal, import TagPicker |
| `assets/src/App.tsx` | Add `/planner/admin` route |
