defmodule Sheetwork.Repo.Migrations.DropDayTagRegistry do
  use Ecto.Migration

  def change do
    # Migrate any registry tags back into context_tags + day_context_tags
    execute """
      INSERT INTO context_tags (name, inserted_at, updated_at)
      SELECT dtr.name, NOW(), NOW()
      FROM day_tag_registry dtr
      WHERE NOT EXISTS (SELECT 1 FROM context_tags ct WHERE ct.name = dtr.name)
    """, ""

    execute """
      INSERT INTO day_context_tags (day_id, context_tag_id)
      SELECT ddt.day_id, ct.id
      FROM day_day_tags ddt
      JOIN day_tag_registry dtr ON dtr.id = ddt.day_tag_registry_id
      JOIN context_tags ct ON ct.name = dtr.name
      ON CONFLICT DO NOTHING
    """, ""

    drop table(:day_day_tags)
    drop table(:day_tag_registry)
  end
end
