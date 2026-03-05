# Plan: Unified Task Model

DB is seeded entirely from YAML — can be wiped and re-imported at any time.
No data migrations needed. Three incremental steps, each verifiable.

## Step 1: Migration (done when: `mix ecto.migrate` succeeds)

Single migration that:
- Drops: `sections`, `checklist_items`, `hints`, `week_slot_items`
- Creates: `containers`, `tasks`
- Adds `container_id` (NOT NULL) to `routines`, `insertions`, `week_slots`

Old schema files stay in place so the app still compiles.
Nothing works end-to-end yet — that's fine, the verify is just `mix ecto.migrate`.

## Step 2: Schemas + Importer (done when: `mix test` passes)

- Create `lib/sheetwork/schema/container.ex`
- Create `lib/sheetwork/schema/task.ex`
- Update `routine.ex`, `insertion.ex`, `week_slot.ex`:
  - Add `belongs_to :container, Container`
  - Add `has_many :tasks, Task`
  - Remove old associations (`has_many :sections`, `has_many :insertion_items`, `has_many :items`)
- Delete: `section.ex`, `checklist_item.ex`, `hint.ex`, `week_slot_item.ex`
- Rewrite `importer.ex`:
  - `build_*` functions produce `%Task{}` structs
  - `persist_*` creates a `Container` row atomically, then inserts tasks with `container_id`
  - Remove `persist_section`, `persist_hint` as separate functions
  - `Routine` carries `tasks:` instead of `sections:`
  - `Insertion` carries `tasks:` instead of `insertion_items:`
  - `WeekSlot` carries `tasks:` instead of `items:`
- Update `test/sheetwork/importer_test.exs` for new struct shapes

## Step 3: Builder + week_inspect (done when: `mix test` + PDF render pass)

- `builder.ex`:
  - `from_week(integer)` preloads `routines: [:container, :tasks]` etc.
  - `ensure_preloaded` updated
  - `resolve_day`: groups `routine.tasks` by kind (`:hint` → hint path; `:item`/`:separator`/`:slot` → checklist path)
  - `extract_core_habits`: reads from tasks
  - `resolve_week_slots`: reads via `week_slot.tasks`
  - `collect_day_item` / `expand_item`: operate on `%Task{}` structs
  - `item_to_raw_map`: add clause for `kind: :hint`
  - `matches_only_insert?`: updated for Task struct
- `week_inspect_live.ex`:
  - `load_week` preloads updated
  - `resolve_schedule` reads tasks grouped by kind
  - `expand_item` / `collect_resolved_items` updated for Task structs
  - Template: sections → tasks rendering
- Update `test/sheetwork/doc/builder_test.exs` fixture preloads
- Verify render integration test passes

## Schema reference

### `containers`
```
id, kind (varchar), name (varchar), timestamps
```
`kind` values: `"routine"`, `"insertion"`, `"week_slot"`

### `tasks`
```
id
kind          varchar   -- :item | :hint | :separator | :slot
text          varchar nullable
container_id  -> containers (NOT NULL)
parent_id     -> tasks nullable
order_key     varchar   -- position string (e.g. "a0", "a1")

important     boolean default false
appointment   boolean default false
core_task     boolean default false
highlight     boolean default false

only_insert   varchar[]
only_tags     varchar[]
except_tags   varchar[]

tags          varchar[]   -- semantic labels (just names, not jsonb maps)
short_name    varchar nullable
slot_name     varchar nullable   -- for :slot kind (was checklist_items.slot_name)

timestamps
```

Note: `tags` is `varchar[]` (plain string array) rather than `{:array, :map}`.
The old `%{"name" => tag}` map format is simplified to bare strings.

### Kind mapping from old schema
| old type | new kind |
|---|---|
| checklist_item :item | :item |
| checklist_item :sub_checklist | :item (children via parent_id) |
| checklist_item :insert | :slot |
| checklist_item :separator | :separator |
| hint | :hint |
| week_slot_item | :item |
