defmodule Sheetwork.Repo.Migrations.AddNewColumnToTasks do
  use Ecto.Migration

  def change do
    alter table(:tasks) do
      add :new_column, :boolean, default: false, null: false
    end
  end
end
