defmodule Sheetwork.Repo.Migrations.CreateWeeks do
  use Ecto.Migration

  def change do
    create table(:weeks) do
      add :start_date, :date, null: false
      add :end_date, :date, null: false
      add :quote_text, :text
      add :quote_author, :string

      timestamps(type: :utc_datetime)
    end
  end
end
