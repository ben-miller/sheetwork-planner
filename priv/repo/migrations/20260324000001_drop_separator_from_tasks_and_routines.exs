defmodule Sheetwork.Repo.Migrations.DropSeparatorFromTasksAndRoutines do
  use Ecto.Migration

  def change do
    alter table(:tasks) do
      remove :separator, :string
    end

    alter table(:routines) do
      remove :separator, :string
    end
  end
end
