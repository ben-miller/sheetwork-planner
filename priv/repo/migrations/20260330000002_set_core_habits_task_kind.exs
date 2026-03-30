defmodule Sheetwork.Repo.Migrations.SetCoreHabitsTaskKind do
  use Ecto.Migration

  def up do
    # The Core Habits routine is stored as a Task in the routine_template container.
    # Give it a dedicated kind so code can identify it structurally instead of by name.
    execute """
    UPDATE tasks
    SET kind = 'core_habits'
    WHERE kind = 'routine'
      AND parent_id IS NULL
      AND text = 'Core Habits'
      AND container_id IN (SELECT container_id FROM routine_template)
    """
  end

  def down do
    execute """
    UPDATE tasks SET kind = 'routine'
    WHERE kind = 'core_habits'
    """
  end
end
