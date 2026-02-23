defmodule Sheetwork.Repo.Migrations.CreateQuotes do
  use Ecto.Migration

  def change do
    create table(:quotes) do
      add :text, :text
      add :author, :string
      add :week_id, references(:weeks, on_delete: :delete_all), null: false
      timestamps(type: :utc_datetime)
    end

    create index(:quotes, [:week_id])

    execute(
      """
      INSERT INTO quotes (text, author, week_id, inserted_at, updated_at)
      SELECT quote_text, quote_author, id, now(), now()
      FROM weeks
      WHERE quote_text IS NOT NULL
      """,
      "DELETE FROM quotes"
    )

    alter table(:weeks) do
      remove :quote_text, :string
      remove :quote_author, :string
    end
  end
end
