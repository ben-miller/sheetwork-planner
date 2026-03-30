defmodule Sheetwork.Repo.Migrations.RenameLayoutCramTag do
  use Ecto.Migration

  def up do
    execute "UPDATE tags SET name = 'layout-crammed' WHERE name = 'layout-cram'"
    execute "UPDATE default_day_tags SET tag_name = 'layout-crammed' WHERE tag_name = 'layout-cram'"
  end

  def down do
    execute "UPDATE tags SET name = 'layout-cram' WHERE name = 'layout-crammed'"
    execute "UPDATE default_day_tags SET tag_name = 'layout-cram' WHERE tag_name = 'layout-crammed'"
  end
end
