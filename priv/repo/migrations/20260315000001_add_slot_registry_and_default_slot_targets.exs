defmodule Sheetwork.Repo.Migrations.AddSlotRegistryAndDefaultSlotTargets do
  use Ecto.Migration

  def up do
    create table(:slot_registry, primary_key: false) do
      add :data, :map, null: false
    end

    create table(:default_slot_targets, primary_key: false) do
      add :data, :map, null: false
    end

    # Seed slot_registry from any week that has it
    execute """
    INSERT INTO slot_registry (data)
    SELECT config->'slot_registry'
    FROM weeks
    WHERE config ? 'slot_registry'
    LIMIT 1
    """

    # Seed default_slot_targets from a week that isn't the 2026-02-23 override
    execute """
    INSERT INTO default_slot_targets (data)
    SELECT config->'slot_targets'
    FROM weeks
    WHERE config ? 'slot_targets'
      AND start_date != '2026-02-23'
    LIMIT 1
    """

    # Strip slot_registry from all weeks — it's now global
    execute "UPDATE weeks SET config = config - 'slot_registry'"

    # Strip slot_targets from all weeks except 2026-02-23 (genuine per-week override)
    execute "UPDATE weeks SET config = config - 'slot_targets' WHERE start_date != '2026-02-23'"
  end

  def down do
    drop table(:slot_registry)
    drop table(:default_slot_targets)
    # Note: week.config slot_registry and slot_targets are not restored on rollback
  end
end
