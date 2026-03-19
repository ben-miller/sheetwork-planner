defmodule Sheetwork.Repo.Migrations.SeedRoutineTemplate do
  use Ecto.Migration

  def up do
    execute """
    DO $$
    DECLARE
      v_source_schedule_id bigint;
      v_container_id bigint;
      v_routine record;
      v_child_task record;
      v_routine_task_id bigint;
      v_routine_pos integer := 0;
      v_child_pos integer;
    BEGIN
      -- Skip if template already exists
      IF EXISTS (SELECT 1 FROM routine_template) THEN
        RETURN;
      END IF;

      -- Find a source daily_schedule: most recent week, earliest day_of_week that has routines
      SELECT ds.id INTO v_source_schedule_id
      FROM daily_schedules ds
      JOIN days d ON d.id = ds.day_id
      JOIN weeks w ON w.id = d.week_id
      WHERE EXISTS (SELECT 1 FROM routines r WHERE r.daily_schedule_id = ds.id)
      ORDER BY w.start_date DESC, d.day_of_week ASC
      LIMIT 1;

      -- Create template container
      INSERT INTO containers (kind, name, inserted_at, updated_at)
      VALUES ('routine_template', 'routine_template', NOW(), NOW())
      RETURNING id INTO v_container_id;

      -- Copy routines (if any source found)
      IF v_source_schedule_id IS NOT NULL THEN
        FOR v_routine IN
          SELECT * FROM routines
          WHERE daily_schedule_id = v_source_schedule_id
          ORDER BY position
        LOOP
          -- Insert a task representing this routine
          INSERT INTO tasks (
            kind, text, container_id, parent_id, order_key,
            important, appointment, core_task, highlight,
            only_insert, only_tags, except_tags, satisfies, applies,
            short_name, slot_name, separator, requires,
            inserted_at, updated_at
          )
          VALUES (
            v_routine.kind, v_routine.name, v_container_id, NULL,
            LPAD(v_routine_pos::text, 4, '0'),
            false, false, false, false,
            '{}', v_routine.only_tags, v_routine.except_tags, '{}', '{}',
            NULL, NULL, v_routine.separator, NULL,
            NOW(), NOW()
          )
          RETURNING id INTO v_routine_task_id;

          v_child_pos := 0;

          -- Copy root tasks from this routine's container into the template
          FOR v_child_task IN
            SELECT * FROM tasks
            WHERE container_id = v_routine.container_id
              AND parent_id IS NULL
            ORDER BY order_key
          LOOP
            INSERT INTO tasks (
              kind, text, container_id, parent_id, order_key,
              important, appointment, core_task, highlight,
              only_insert, only_tags, except_tags, satisfies, applies,
              short_name, slot_name, separator, requires,
              inserted_at, updated_at
            )
            VALUES (
              v_child_task.kind, v_child_task.text, v_container_id,
              v_routine_task_id, LPAD(v_child_pos::text, 4, '0'),
              v_child_task.important, v_child_task.appointment,
              v_child_task.core_task, v_child_task.highlight,
              v_child_task.only_insert, v_child_task.only_tags,
              v_child_task.except_tags, v_child_task.satisfies,
              v_child_task.applies, v_child_task.short_name,
              v_child_task.slot_name, NULL, v_child_task.requires,
              NOW(), NOW()
            );

            v_child_pos := v_child_pos + 1;
          END LOOP;

          v_routine_pos := v_routine_pos + 1;
        END LOOP;
      END IF;

      -- Insert the singleton row
      INSERT INTO routine_template (container_id, inserted_at, updated_at)
      VALUES (v_container_id, NOW(), NOW());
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
      DELETE FROM routine_template;
      IF v_container_id IS NOT NULL THEN
        DELETE FROM containers WHERE id = v_container_id;
      END IF;
    END;
    $$
    """
  end
end
