defmodule Sheetwork.Repo.Migrations.AddSlotTracks do
  use Ecto.Migration

  def up do
    # ── 1. Create slot_tracks ────────────────────────────────────────────────
    create table(:slot_tracks) do
      add :name,         :string, null: false
      add :display_name, :string
      add :scope,        :string, null: false, default: "day"

      timestamps(type: :utc_datetime)
    end

    create unique_index(:slot_tracks, [:name])

    # ── 2. Seed slot_tracks from existing insertions ─────────────────────────
    execute """
    INSERT INTO slot_tracks (name, scope, inserted_at, updated_at)
    SELECT DISTINCT i.name, 'day', now(), now()
    FROM insertions i
    WHERE i.name IS NOT NULL
    ON CONFLICT (name) DO NOTHING
    """

    # Seed week-scoped tracks from week_slots (may overlap — update scope to 'week')
    execute """
    INSERT INTO slot_tracks (name, scope, inserted_at, updated_at)
    SELECT DISTINCT ws.slot_type, 'week', now(), now()
    FROM week_slots ws
    WHERE ws.slot_type IS NOT NULL
    ON CONFLICT (name) DO UPDATE SET scope = 'week'
    """

    # ── 3. Extend containers ─────────────────────────────────────────────────
    alter table(:containers) do
      add :slot_track_id, references(:slot_tracks, on_delete: :restrict), null: true
      add :day_id,        references(:days,         on_delete: :delete_all), null: true
      add :week_id,       references(:weeks,        on_delete: :delete_all), null: true
      add :position,      :integer, null: true
    end

    # Remove name (was just a copy of insertion/slot name — now redundant)
    alter table(:containers) do
      remove :name
    end

    # ── 4. Migrate insertions → containers ───────────────────────────────────
    execute """
    UPDATE containers c
    SET slot_track_id = st.id,
        day_id        = i.day_id
    FROM insertions i
    JOIN slot_tracks st ON st.name = i.name
    WHERE c.id = i.container_id
    """

    # ── 5. Migrate week_slots → containers ───────────────────────────────────
    execute """
    UPDATE containers c
    SET slot_track_id = st.id,
        week_id       = ws.week_id,
        position      = ws.position
    FROM week_slots ws
    JOIN slot_tracks st ON st.name = ws.slot_type
    WHERE c.id = ws.container_id
    """

    # ── 6. Add slot_track_id to tasks ────────────────────────────────────────
    alter table(:tasks) do
      add :slot_track_id, references(:slot_tracks, on_delete: :nilify_all), null: true
    end

    execute """
    UPDATE tasks t
    SET slot_track_id = st.id
    FROM slot_tracks st
    WHERE t.slot_name = st.name
      AND t.kind = 'slot'
    """

    alter table(:tasks) do
      remove :slot_name
    end

    # ── 7. Drop the now-redundant tables ─────────────────────────────────────
    drop table(:insertions)
    drop table(:week_slots)
    drop table(:slot_registry)
    drop table(:default_slot_targets)

    # ── 8. Indexes for common query patterns ─────────────────────────────────
    create index(:containers, [:slot_track_id])
    create index(:containers, [:day_id])
    create index(:containers, [:week_id])
    create unique_index(:containers, [:slot_track_id, :day_id],
      where: "kind = 'insertion'",
      name: :containers_slot_track_day_unique)
    create unique_index(:containers, [:slot_track_id, :week_id],
      where: "kind = 'week_slot'",
      name: :containers_slot_track_week_unique)
    create index(:tasks, [:slot_track_id])
  end

  def down do
    raise "This migration is not reversible — use a snapshot restore instead."
  end
end
