defmodule Sheetwork.Repo.Migrations.DropReflectionPrompts do
  use Ecto.Migration

  def change do
    drop table(:reflection_prompts)
  end
end
