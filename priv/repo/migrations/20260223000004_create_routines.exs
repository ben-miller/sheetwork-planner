defmodule Sheetwork.Repo.Migrations.CreateRoutines do
  use Ecto.Migration

  def change do
    create table(:routines) do
      add :position, :integer, null: false
      add :name, :string, null: false
      add :daily_schedule_id, references(:daily_schedules, on_delete: :delete_all), null: false

      timestamps(type: :utc_datetime)
    end

    create index(:routines, [:daily_schedule_id])
  end
end
