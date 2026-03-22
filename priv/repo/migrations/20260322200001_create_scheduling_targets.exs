defmodule Sheetwork.Repo.Migrations.CreateSchedulingTargets do
  use Ecto.Migration

  def up do
    create table(:scheduling_targets) do
      add :name,         :string, null: false
      add :display_name, :string
      add :tags,         {:array, :string}, null: false, default: []
      add :target,       :string
      add :important,    :boolean, null: false, default: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:scheduling_targets, [:name])

    # Migrate the non-slot rows from slot_tracks (errands stays in slot_tracks — it's also a real slot)
    execute """
    INSERT INTO scheduling_targets (name, display_name, tags, target, important, inserted_at, updated_at)
    SELECT name, display_name, tags, target, important, now(), now()
    FROM slot_tracks
    WHERE name IN (
      'admin-task', 'avoidance-task', 'chores', 'dance-practice',
      'japanese', 'long-session', 'market-test', 'shopping-trip', 'social-outing', 'tiny-trip'
    )
    """

    # Delete looking_for (empty containers first, then the track)
    execute "DELETE FROM containers WHERE slot_track_id = (SELECT id FROM slot_tracks WHERE name = 'looking_for')"
    execute "DELETE FROM slot_tracks WHERE name = 'looking_for'"

    # Delete the empty week_slot containers for scheduling-target tracks (importer created these incorrectly)
    execute """
    DELETE FROM containers
    WHERE kind = 'week_slot'
      AND slot_track_id IN (
        SELECT id FROM slot_tracks WHERE name IN (
          'admin-task', 'avoidance-task', 'chores', 'dance-practice',
          'japanese', 'long-session', 'market-test', 'shopping-trip', 'social-outing', 'tiny-trip'
        )
      )
    """

    # Delete the moved rows from slot_tracks
    execute """
    DELETE FROM slot_tracks
    WHERE name IN (
      'admin-task', 'avoidance-task', 'chores', 'dance-practice',
      'japanese', 'long-session', 'market-test', 'shopping-trip', 'social-outing', 'tiny-trip'
    )
    """

    # Drop scheduling-criteria columns from slot_tracks — they belong to scheduling_targets
    alter table(:slot_tracks) do
      remove :tags
      remove :target
      remove :important
    end
  end

  def down do
    raise "Not reversible — restore from backup"
  end
end
