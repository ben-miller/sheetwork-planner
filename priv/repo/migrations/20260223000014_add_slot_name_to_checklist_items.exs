defmodule Sheetwork.Repo.Migrations.AddSlotNameToChecklistItems do
  use Ecto.Migration

  def change do
    alter table(:checklist_items) do
      add :slot_name, :string
    end
  end
end
