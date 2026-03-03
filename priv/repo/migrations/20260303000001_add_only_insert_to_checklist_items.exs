defmodule Sheetwork.Repo.Migrations.AddOnlyInsertToChecklistItems do
  use Ecto.Migration

  def change do
    alter table(:checklist_items) do
      add :only_insert, {:array, :string}, default: [], null: false
    end
  end
end
