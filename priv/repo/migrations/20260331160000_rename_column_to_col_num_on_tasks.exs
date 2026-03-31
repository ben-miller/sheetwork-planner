defmodule Sheetwork.Repo.Migrations.RenameColumnToColNumOnTasks do
  use Ecto.Migration

  def change do
    rename table(:tasks), :column, to: :col_num
  end
end
