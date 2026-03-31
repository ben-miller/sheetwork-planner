defmodule Sheetwork.Repo.Migrations.DropNewColumnFromTasks do
  use Ecto.Migration

  def change do
    alter table(:tasks) do
      remove :new_column
    end
  end
end
