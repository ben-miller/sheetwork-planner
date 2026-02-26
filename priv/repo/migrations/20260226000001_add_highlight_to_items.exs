defmodule Sheetwork.Repo.Migrations.AddHighlightToItems do
  use Ecto.Migration

  def change do
    alter table(:checklist_items) do
      add :highlight, :boolean, null: false, default: false
    end

    alter table(:insertion_items) do
      add :highlight, :boolean, null: false, default: false
    end
  end
end
