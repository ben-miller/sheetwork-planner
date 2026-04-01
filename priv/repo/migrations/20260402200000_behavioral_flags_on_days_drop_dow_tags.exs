defmodule Sheetwork.Repo.Migrations.BehavioralFlagsOnDaysDropDowTags do
  use Ecto.Migration

  def up do
    # Add behavioral flag columns to days
    alter table(:days) do
      add :layout, :string, null: true
      add :exclude_agenda, :boolean, default: false, null: false
    end

    # Data migration: promote behavioral context-tags → day columns (before deleting rows)
    execute """
      UPDATE days d
      SET layout = 'pinned'
      FROM day_context_tags dct
      JOIN context_tags ct ON ct.id = dct.context_tag_id
      WHERE dct.day_id = d.id AND ct.name = 'layout-pinned'
    """

    execute """
      UPDATE days d
      SET layout = 'crammed'
      FROM day_context_tags dct
      JOIN context_tags ct ON ct.id = dct.context_tag_id
      WHERE dct.day_id = d.id AND ct.name = 'layout-crammed'
    """

    execute """
      UPDATE days d
      SET exclude_agenda = true
      FROM day_context_tags dct
      JOIN context_tags ct ON ct.id = dct.context_tag_id
      WHERE dct.day_id = d.id AND ct.name = 'exclude-agenda'
    """

    # Delete behavioral tags (cascades day_context_tags join rows via FK)
    execute "DELETE FROM context_tags WHERE name IN ('layout-pinned', 'layout-crammed', 'exclude-agenda')"
    execute "DELETE FROM default_day_tags WHERE tag_name IN ('layout-pinned', 'layout-crammed', 'exclude-agenda')"

    # Drop day-of-week tags — always derivable from day_of_week, no DB representation needed
    execute "DELETE FROM context_tags WHERE name IN ('mon','tue','wed','thu','fri','sat','sun','weekday','weekend')"
  end

  def down do
    alter table(:days) do
      remove :layout
      remove :exclude_agenda
    end
    # Data (deleted tag rows) cannot be restored
  end
end
