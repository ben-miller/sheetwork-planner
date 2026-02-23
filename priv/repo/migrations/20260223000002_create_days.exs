defmodule Sheetwork.Repo.Migrations.CreateDays do
  use Ecto.Migration

  def change do
    create table(:days) do
      add :date, :date, null: false
      add :day_of_week, :integer, null: false
      add :tags, {:array, :string}, default: [], null: false
      add :week_id, references(:weeks, on_delete: :delete_all), null: false

      timestamps(type: :utc_datetime)
    end

    create index(:days, [:week_id])
    create unique_index(:days, [:date])
  end
end
