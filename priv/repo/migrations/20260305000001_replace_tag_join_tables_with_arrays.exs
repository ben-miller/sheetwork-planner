defmodule Sheetwork.Repo.Migrations.ReplaceTagJoinTablesWithArrays do
  use Ecto.Migration

  def change do
    # Add varchar[] columns to all four tables
    for table <- [:checklist_items, :hints, :routines, :reflection_prompts] do
      alter table(table) do
        add :only_tags,   {:array, :string}, null: false, default: []
        add :except_tags, {:array, :string}, null: false, default: []
      end
    end

    # Drop the 8 join tables
    drop table(:checklist_item_only_tags)
    drop table(:checklist_item_except_tags)
    drop table(:hint_only_tags)
    drop table(:hint_except_tags)
    drop table(:routine_only_tags)
    drop table(:routine_except_tags)
    drop table(:reflection_prompt_only_tags)
    drop table(:reflection_prompt_except_tags)
  end
end
