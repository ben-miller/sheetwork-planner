defmodule Sheetwork.Repo.Migrations.CreateNamedLists do
  use Ecto.Migration

  def change do
    create table(:named_lists) do
      add :name, :string, null: false
      add :display_name, :string
      add :day_id, references(:days, on_delete: :delete_all), null: false

      timestamps(type: :utc_datetime)
    end

    create index(:named_lists, [:day_id])
  end
end
