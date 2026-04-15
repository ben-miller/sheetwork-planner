defmodule Sheetwork.Repo.Migrations.FixDaysUniqueConstraintForMultiuser do
  use Ecto.Migration

  def change do
    drop unique_index(:days, [:date])
    create unique_index(:days, [:week_id, :date])
  end
end
