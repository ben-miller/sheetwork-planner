defmodule Sheetwork.Repo.Migrations.AddColumnToTasks do
  use Ecto.Migration

  def change do
    alter table(:tasks) do
      add :column, :integer
    end
  end
end
