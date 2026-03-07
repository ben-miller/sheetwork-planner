defmodule Sheetwork.Repo.Migrations.UniqueWeekStartDate do
  use Ecto.Migration

  def change do
    create unique_index(:weeks, [:start_date])
  end
end
