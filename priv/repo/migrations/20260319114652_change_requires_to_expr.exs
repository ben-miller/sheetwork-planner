defmodule Sheetwork.Repo.Migrations.ChangeRequiresToExpr do
  use Ecto.Migration

  def up do
    execute "ALTER TABLE tasks ALTER COLUMN requires DROP NOT NULL"
    execute "ALTER TABLE tasks ALTER COLUMN requires DROP DEFAULT"
    execute """
      ALTER TABLE tasks
      ALTER COLUMN requires TYPE text
      USING CASE
        WHEN array_length(requires, 1) IS NULL THEN NULL
        ELSE array_to_string(requires, ' OR ')
      END
    """
  end

  def down do
    execute """
      ALTER TABLE tasks
      ALTER COLUMN requires TYPE text[]
      USING CASE
        WHEN requires IS NULL THEN ARRAY[]::text[]
        ELSE string_to_array(requires, ' OR ')
      END
    """
    execute "ALTER TABLE tasks ALTER COLUMN requires SET DEFAULT '{}'"
    execute "ALTER TABLE tasks ALTER COLUMN requires SET NOT NULL"
  end
end
