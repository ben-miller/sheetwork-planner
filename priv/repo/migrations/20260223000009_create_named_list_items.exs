defmodule Sheetwork.Repo.Migrations.CreateNamedListItems do
  use Ecto.Migration

  def change do
    create table(:named_list_items) do
      add :position, :integer, null: false
      add :text, :text
      add :important, :boolean, default: false, null: false
      add :named_list_id, references(:named_lists, on_delete: :delete_all), null: false

      timestamps(type: :utc_datetime)
    end

    create index(:named_list_items, [:named_list_id])
  end
end
