defmodule Sheetwork.Repo.Migrations.AddFlagsToChecklistItems do
  use Ecto.Migration

  def change do
    alter table(:checklist_items) do
      add :appointment, :boolean, null: false, default: false
      add :core_task,   :boolean, null: false, default: false
    end
  end
end
