defmodule Sheetwork.Repo.Migrations.CreateDailySchedules do
  use Ecto.Migration

  def change do
    create table(:daily_schedules) do
      add :day_id, references(:days, on_delete: :delete_all), null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:daily_schedules, [:day_id])
  end
end
