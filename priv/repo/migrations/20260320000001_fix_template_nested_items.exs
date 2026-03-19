defmodule Sheetwork.Repo.Migrations.FixTemplateNestedItems do
  use Ecto.Migration

  # The original seed (20260319210000) only copied root tasks of each routine's
  # container — it missed sub-items (grandchildren of the routine-task).
  # This migration adds them back from the known YAML structure.
  #
  # Items that need children added (routine → item → children):
  #   Midday / Class        → Process notes, Skip caffeine, slot:at_school
  #   Midday / Gym          → slot:at_gym, Shower
  #   Midday / LIFE         → slot:life_pm
  #   Midday / 711          → slot:combini_pm
  #   Evening / Cook        → slot:cook_dinner
  #   Evening / Eat dinner  → Salad (important)
  #   Crush It / Dev project → Clean up, Plan, Develop, Release

  def up do
    execute """
    DO $$
    DECLARE
      v_container_id bigint;
      v_routine_id   bigint;
      v_item_id      bigint;
    BEGIN
      SELECT container_id INTO v_container_id FROM routine_template LIMIT 1;
      IF v_container_id IS NULL THEN RETURN; END IF;

      -- ── Midday / Class ──────────────────────────────────────────────────────
      SELECT id INTO v_routine_id FROM tasks
        WHERE container_id = v_container_id AND parent_id IS NULL AND text = 'Midday' LIMIT 1;

      SELECT id INTO v_item_id FROM tasks
        WHERE container_id = v_container_id AND parent_id = v_routine_id AND text = 'Class' LIMIT 1;

      IF v_item_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM tasks WHERE container_id = v_container_id AND parent_id = v_item_id
      ) THEN
        INSERT INTO tasks (kind, text, container_id, parent_id, order_key, important, appointment, core_task, highlight, only_insert, only_tags, except_tags, satisfies, applies, inserted_at, updated_at)
        VALUES
          ('item', 'Process notes',  v_container_id, v_item_id, '0000', false, false, false, false, '{}', '{}', '{}', '{}', '{}', NOW(), NOW()),
          ('item', 'Skip caffeine',  v_container_id, v_item_id, '0001', false, false, false, false, '{}', '{}', '{}', '{}', '{}', NOW(), NOW()),
          ('slot', NULL,             v_container_id, v_item_id, '0002', true,  false, false, false, '{}', '{}', '{}', '{}', '{}', NOW(), NOW());

        UPDATE tasks SET slot_name = 'at_school'
          WHERE container_id = v_container_id AND parent_id = v_item_id AND order_key = '0002';
      END IF;

      -- ── Midday / Gym ────────────────────────────────────────────────────────
      SELECT id INTO v_item_id FROM tasks
        WHERE container_id = v_container_id AND parent_id = v_routine_id AND text = 'Gym' LIMIT 1;

      IF v_item_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM tasks WHERE container_id = v_container_id AND parent_id = v_item_id
      ) THEN
        INSERT INTO tasks (kind, text, container_id, parent_id, order_key, important, appointment, core_task, highlight, only_insert, only_tags, except_tags, satisfies, applies, inserted_at, updated_at)
        VALUES
          ('slot', NULL,    v_container_id, v_item_id, '0000', true,  false, false, false, '{}', '{}', '{}', '{}', '{}', NOW(), NOW()),
          ('item', 'Shower', v_container_id, v_item_id, '0001', false, false, false, false, '{}', '{}', '{}', '{}', '{}', NOW(), NOW());

        UPDATE tasks SET slot_name = 'at_gym'
          WHERE container_id = v_container_id AND parent_id = v_item_id AND order_key = '0000';
      END IF;

      -- ── Midday / LIFE ───────────────────────────────────────────────────────
      SELECT id INTO v_item_id FROM tasks
        WHERE container_id = v_container_id AND parent_id = v_routine_id AND text = 'LIFE' LIMIT 1;

      IF v_item_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM tasks WHERE container_id = v_container_id AND parent_id = v_item_id
      ) THEN
        INSERT INTO tasks (kind, text, container_id, parent_id, order_key, important, appointment, core_task, highlight, only_insert, only_tags, except_tags, satisfies, applies, inserted_at, updated_at)
        VALUES ('slot', NULL, v_container_id, v_item_id, '0000', true, false, false, false, '{}', '{}', '{}', '{}', '{}', NOW(), NOW());

        UPDATE tasks SET slot_name = 'life_pm'
          WHERE container_id = v_container_id AND parent_id = v_item_id AND order_key = '0000';
      END IF;

      -- ── Midday / 711 ────────────────────────────────────────────────────────
      SELECT id INTO v_item_id FROM tasks
        WHERE container_id = v_container_id AND parent_id = v_routine_id AND text = '711' LIMIT 1;

      IF v_item_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM tasks WHERE container_id = v_container_id AND parent_id = v_item_id
      ) THEN
        INSERT INTO tasks (kind, text, container_id, parent_id, order_key, important, appointment, core_task, highlight, only_insert, only_tags, except_tags, satisfies, applies, inserted_at, updated_at)
        VALUES ('slot', NULL, v_container_id, v_item_id, '0000', true, false, false, false, '{}', '{}', '{}', '{}', '{}', NOW(), NOW());

        UPDATE tasks SET slot_name = 'combini_pm'
          WHERE container_id = v_container_id AND parent_id = v_item_id AND order_key = '0000';
      END IF;

      -- ── Evening / Cook ──────────────────────────────────────────────────────
      SELECT id INTO v_routine_id FROM tasks
        WHERE container_id = v_container_id AND parent_id IS NULL AND text = 'Evening' LIMIT 1;

      SELECT id INTO v_item_id FROM tasks
        WHERE container_id = v_container_id AND parent_id = v_routine_id AND text = 'Cook' LIMIT 1;

      IF v_item_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM tasks WHERE container_id = v_container_id AND parent_id = v_item_id
      ) THEN
        INSERT INTO tasks (kind, text, container_id, parent_id, order_key, important, appointment, core_task, highlight, only_insert, only_tags, except_tags, satisfies, applies, inserted_at, updated_at)
        VALUES ('slot', NULL, v_container_id, v_item_id, '0000', true, false, false, false, '{}', '{}', '{}', '{}', '{}', NOW(), NOW());

        UPDATE tasks SET slot_name = 'cook_dinner'
          WHERE container_id = v_container_id AND parent_id = v_item_id AND order_key = '0000';
      END IF;

      -- ── Evening / Eat dinner ────────────────────────────────────────────────
      SELECT id INTO v_item_id FROM tasks
        WHERE container_id = v_container_id AND parent_id = v_routine_id AND text = 'Eat dinner' LIMIT 1;

      IF v_item_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM tasks WHERE container_id = v_container_id AND parent_id = v_item_id
      ) THEN
        INSERT INTO tasks (kind, text, container_id, parent_id, order_key, important, appointment, core_task, highlight, only_insert, only_tags, except_tags, satisfies, applies, inserted_at, updated_at)
        VALUES ('item', 'Salad', v_container_id, v_item_id, '0000', true, false, false, false, '{}', '{}', '{}', '{}', '{}', NOW(), NOW());
      END IF;

      -- ── Crush It / Dev project ──────────────────────────────────────────────
      SELECT id INTO v_routine_id FROM tasks
        WHERE container_id = v_container_id AND parent_id IS NULL AND text = 'Crush It' LIMIT 1;

      SELECT id INTO v_item_id FROM tasks
        WHERE container_id = v_container_id AND parent_id = v_routine_id AND text = 'Dev project' LIMIT 1;

      IF v_item_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM tasks WHERE container_id = v_container_id AND parent_id = v_item_id
      ) THEN
        INSERT INTO tasks (kind, text, container_id, parent_id, order_key, important, appointment, core_task, highlight, only_insert, only_tags, except_tags, satisfies, applies, inserted_at, updated_at)
        VALUES
          ('item', 'Clean up', v_container_id, v_item_id, '0000', false, false, false, false, '{}', '{}', '{}', '{}', '{}', NOW(), NOW()),
          ('item', 'Plan',     v_container_id, v_item_id, '0001', false, false, false, false, '{}', '{}', '{}', '{}', '{}', NOW(), NOW()),
          ('item', 'Develop',  v_container_id, v_item_id, '0002', false, false, false, false, '{}', '{}', '{}', '{}', '{}', NOW(), NOW()),
          ('item', 'Release',  v_container_id, v_item_id, '0003', false, false, false, false, '{}', '{}', '{}', '{}', '{}', NOW(), NOW());
      END IF;

    END;
    $$
    """
  end

  def down do
    execute """
    DO $$
    DECLARE v_container_id bigint;
    BEGIN
      SELECT container_id INTO v_container_id FROM routine_template LIMIT 1;
      IF v_container_id IS NULL THEN RETURN; END IF;
      -- Remove grandchildren (tasks whose parent has a parent in this container)
      DELETE FROM tasks
      WHERE container_id = v_container_id
        AND parent_id IN (
          SELECT id FROM tasks WHERE container_id = v_container_id AND parent_id IS NOT NULL
        );
    END;
    $$
    """
  end
end
