defmodule Sheetwork.Repo.Migrations.ReindexColNumToZeroBased do
  use Ecto.Migration

  def up do
    execute "UPDATE tasks SET col_num = col_num - 1 WHERE col_num IS NOT NULL"
  end

  def down do
    execute "UPDATE tasks SET col_num = col_num + 1 WHERE col_num IS NOT NULL"
  end
end
