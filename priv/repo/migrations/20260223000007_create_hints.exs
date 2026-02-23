defmodule Sheetwork.Repo.Migrations.CreateHints do
  use Ecto.Migration

  def change do
    create table(:hints) do
      add :position, :integer, null: false
      add :text, :text
      add :section_id, references(:sections, on_delete: :delete_all), null: false

      timestamps(type: :utc_datetime)
    end

    create index(:hints, [:section_id])
  end
end
