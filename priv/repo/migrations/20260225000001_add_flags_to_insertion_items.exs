defmodule Sheetwork.Repo.Migrations.AddFlagsToInsertionItems do
  use Ecto.Migration

  def change do
    alter table(:insertion_items) do
      add :appointment, :boolean, null: false, default: false
      add :core_task,   :boolean, null: false, default: false
    end
  end
end
