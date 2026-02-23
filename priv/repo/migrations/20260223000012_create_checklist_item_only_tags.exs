defmodule Sheetwork.Repo.Migrations.CreateChecklistItemOnlyTags do
  use Ecto.Migration

  def change do
    create table(:checklist_item_only_tags, primary_key: false) do
      add :checklist_item_id, references(:checklist_items, on_delete: :delete_all), null: false
      add :tag_id, references(:tags, on_delete: :delete_all), null: false
    end

    create index(:checklist_item_only_tags, [:checklist_item_id])
    create index(:checklist_item_only_tags, [:tag_id])
  end
end
