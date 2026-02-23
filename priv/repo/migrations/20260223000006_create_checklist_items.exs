defmodule Sheetwork.Repo.Migrations.CreateChecklistItems do
  use Ecto.Migration

  def change do
    create table(:checklist_items) do
      add :position, :integer, null: false
      add :type, :string, null: false
      add :text, :text
      add :important, :boolean, default: false, null: false
      add :section_id, references(:sections, on_delete: :delete_all), null: false
      add :parent_id, references(:checklist_items, on_delete: :nilify_all)

      timestamps(type: :utc_datetime)
    end

    create index(:checklist_items, [:section_id])
    create index(:checklist_items, [:parent_id])
  end
end
