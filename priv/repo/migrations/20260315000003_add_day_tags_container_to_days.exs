defmodule Sheetwork.Repo.Migrations.AddDayTagsContainerToDays do
  use Ecto.Migration

  def up do
    alter table(:days) do
      add :day_tags_container_id, references(:containers, on_delete: :restrict), null: true
    end

    flush()

    execute """
    WITH new_containers AS (
      INSERT INTO containers (kind, inserted_at, updated_at)
      SELECT 'day_tags', now(), now()
      FROM days
      ORDER BY id
      RETURNING id
    ),
    numbered_containers AS (
      SELECT id, row_number() OVER (ORDER BY id) AS rn FROM new_containers
    ),
    numbered_days AS (
      SELECT id, row_number() OVER (ORDER BY id) AS rn FROM days
    )
    UPDATE days
    SET day_tags_container_id = nc.id
    FROM numbered_days nd JOIN numbered_containers nc ON nd.rn = nc.rn
    WHERE days.id = nd.id
    """

    execute "ALTER TABLE days ALTER COLUMN day_tags_container_id SET NOT NULL"

    create unique_index(:days, [:day_tags_container_id])
  end

  def down do
    drop unique_index(:days, [:day_tags_container_id])

    alter table(:days) do
      remove :day_tags_container_id
    end
  end
end
