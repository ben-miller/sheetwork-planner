defmodule Sheetwork.Repo.Migrations.SeedWeekdayDefaultTag do
  use Ecto.Migration

  def up do
    # Ensure tag exists
    execute """
      INSERT INTO tags (name, label, inserted_at, updated_at)
      VALUES ('weekday', 'Weekday', NOW(), NOW())
      ON CONFLICT (name) DO NOTHING
    """

    # Seed default_day_tags for Mon–Fri
    execute """
      INSERT INTO default_day_tags (day_of_week, tag_name)
      VALUES (1, 'weekday'), (2, 'weekday'), (3, 'weekday'), (4, 'weekday'), (5, 'weekday')
      ON CONFLICT DO NOTHING
    """

    # Backfill existing weekday days
    execute """
      INSERT INTO day_tags (day_id, tag_id)
      SELECT d.id, t.id
      FROM days d
      JOIN tags t ON t.name = 'weekday'
      WHERE d.day_of_week BETWEEN 1 AND 5
      ON CONFLICT DO NOTHING
    """
  end

  def down do
    execute "DELETE FROM default_day_tags WHERE tag_name = 'weekday'"
  end
end
