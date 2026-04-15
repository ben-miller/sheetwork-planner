defmodule Sheetwork.Repo.Migrations.AddUserIdToUserOwnedTables do
  use Ecto.Migration

  def up do
    # Create a seed user to receive any existing rows.
    # This is a dev/test-only migration; prod starts with an empty DB.
    execute """
      INSERT INTO users (email, confirmed_at, inserted_at, updated_at)
      VALUES ('seed@sheetwork.local', NOW(), NOW(), NOW())
      ON CONFLICT (email) DO NOTHING
    """

    # ── weeks ─────────────────────────────────────────────────────────────────────

    alter table(:weeks) do
      add :user_id, references(:users, on_delete: :delete_all)
    end

    execute "UPDATE weeks SET user_id = (SELECT id FROM users WHERE email = 'seed@sheetwork.local')"
    execute "ALTER TABLE weeks ALTER COLUMN user_id SET NOT NULL"

    drop_if_exists index(:weeks, [:start_date])
    create unique_index(:weeks, [:user_id, :start_date])
    create index(:weeks, [:user_id])

    # ── routine_template ──────────────────────────────────────────────────────────

    alter table(:routine_template) do
      add :user_id, references(:users, on_delete: :delete_all)
    end

    execute "UPDATE routine_template SET user_id = (SELECT id FROM users WHERE email = 'seed@sheetwork.local')"
    execute "ALTER TABLE routine_template ALTER COLUMN user_id SET NOT NULL"

    create unique_index(:routine_template, [:user_id])

    # ── routine_template_snapshots ────────────────────────────────────────────────
    # Snapshots are keyed by (routine_template_id, valid_from) rather than user_id directly.

    alter table(:routine_template_snapshots) do
      add :routine_template_id, references(:routine_template, on_delete: :delete_all)
    end

    execute """
      UPDATE routine_template_snapshots
      SET routine_template_id = (SELECT id FROM routine_template LIMIT 1)
    """

    execute "ALTER TABLE routine_template_snapshots ALTER COLUMN routine_template_id SET NOT NULL"

    drop_if_exists unique_index(:routine_template_snapshots, [:valid_from])
    create unique_index(:routine_template_snapshots, [:routine_template_id, :valid_from])

    # ── slot_tracks ───────────────────────────────────────────────────────────────

    alter table(:slot_tracks) do
      add :user_id, references(:users, on_delete: :delete_all)
    end

    execute "UPDATE slot_tracks SET user_id = (SELECT id FROM users WHERE email = 'seed@sheetwork.local')"
    execute "ALTER TABLE slot_tracks ALTER COLUMN user_id SET NOT NULL"

    drop_if_exists unique_index(:slot_tracks, [:name])
    create unique_index(:slot_tracks, [:user_id, :name])
    create index(:slot_tracks, [:user_id])

    # ── app_settings ──────────────────────────────────────────────────────────────

    alter table(:app_settings) do
      add :user_id, references(:users, on_delete: :delete_all)
    end

    execute "UPDATE app_settings SET user_id = (SELECT id FROM users WHERE email = 'seed@sheetwork.local')"
    execute "ALTER TABLE app_settings ALTER COLUMN user_id SET NOT NULL"

    drop_if_exists unique_index(:app_settings, [:key])
    create unique_index(:app_settings, [:user_id, :key])
    create index(:app_settings, [:user_id])
  end

  def down do
    alter table(:app_settings) do
      remove :user_id
    end
    drop_if_exists unique_index(:app_settings, [:user_id, :key])
    drop_if_exists index(:app_settings, [:user_id])
    create unique_index(:app_settings, [:key])

    alter table(:slot_tracks) do
      remove :user_id
    end
    drop_if_exists unique_index(:slot_tracks, [:user_id, :name])
    drop_if_exists index(:slot_tracks, [:user_id])
    create unique_index(:slot_tracks, [:name])

    alter table(:routine_template_snapshots) do
      remove :routine_template_id
    end
    drop_if_exists unique_index(:routine_template_snapshots, [:routine_template_id, :valid_from])
    create unique_index(:routine_template_snapshots, [:valid_from])

    alter table(:routine_template) do
      remove :user_id
    end
    drop_if_exists unique_index(:routine_template, [:user_id])

    alter table(:weeks) do
      remove :user_id
    end
    drop_if_exists unique_index(:weeks, [:user_id, :start_date])
    drop_if_exists index(:weeks, [:user_id])
    create unique_index(:weeks, [:start_date])
  end
end
