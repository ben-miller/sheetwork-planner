defmodule Sheetwork.Repo.Migrations.DropRoutinesAndDailySchedules do
  use Ecto.Migration

  def up do
    drop table(:routines)
    drop table(:daily_schedules)
  end

  def down do
    raise "irreversible migration"
  end
end
