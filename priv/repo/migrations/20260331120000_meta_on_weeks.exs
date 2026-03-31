defmodule Sheetwork.Repo.Migrations.MetaOnWeeks do
  use Ecto.Migration

  def up do
    # Add meta JSONB to weeks
    alter table(:weeks) do
      add :meta, :map, default: %{}, null: false
    end

    # Migrate existing quotes into weeks.meta
    execute """
    UPDATE weeks w
    SET meta = jsonb_build_object('quote', jsonb_build_object('text', q.text, 'author', q.author))
    FROM quotes q
    WHERE q.week_id = w.id
    """

    # Drop quotes table
    drop table(:quotes)

    # Create default_meta singleton (no PK, single row)
    create table(:default_meta, primary_key: false) do
      add :data, :map, default: %{}, null: false
    end

    # Migrate default_quote into default_meta
    execute """
    INSERT INTO default_meta (data)
    SELECT jsonb_build_object('quote', jsonb_build_object('text', text, 'author', author))
    FROM default_quote
    LIMIT 1
    """

    # Drop default_quote table
    drop table(:default_quote)
  end

  def down do
    raise "irreversible migration"
  end
end
