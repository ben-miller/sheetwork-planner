defmodule Sheetwork.Repo.Migrations.CreateDayTagRegistry do
  use Ecto.Migration

  def change do
    create table(:day_tag_registry) do
      add :name, :string, null: false
      timestamps(type: :utc_datetime)
    end

    create unique_index(:day_tag_registry, [:name])

    create table(:day_day_tags, primary_key: false) do
      add :day_id, references(:days, on_delete: :delete_all), null: false
      add :day_tag_registry_id, references(:day_tag_registry, on_delete: :delete_all), null: false
    end

    create index(:day_day_tags, [:day_id])
    create unique_index(:day_day_tags, [:day_id, :day_tag_registry_id])

    # Migrate open-day from context_tags → day_tag_registry
    execute """
      INSERT INTO day_tag_registry (name, inserted_at, updated_at)
      SELECT 'open-day', NOW(), NOW()
      WHERE EXISTS (SELECT 1 FROM context_tags WHERE name = 'open-day')
    """, ""

    execute """
      INSERT INTO day_day_tags (day_id, day_tag_registry_id)
      SELECT dct.day_id, dtr.id
      FROM day_context_tags dct
      JOIN context_tags ct ON ct.id = dct.context_tag_id
      JOIN day_tag_registry dtr ON dtr.name = 'open-day'
      WHERE ct.name = 'open-day'
      ON CONFLICT DO NOTHING
    """, ""

    execute "DELETE FROM context_tags WHERE name = 'open-day'", ""
  end
end
