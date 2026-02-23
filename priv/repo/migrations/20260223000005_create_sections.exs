defmodule Sheetwork.Repo.Migrations.CreateSections do
  use Ecto.Migration

  def change do
    create table(:sections) do
      add :position, :integer, null: false
      add :type, :string, null: false
      add :name, :string
      add :routine_id, references(:routines, on_delete: :delete_all), null: false

      timestamps(type: :utc_datetime)
    end

    create index(:sections, [:routine_id])
  end
end
