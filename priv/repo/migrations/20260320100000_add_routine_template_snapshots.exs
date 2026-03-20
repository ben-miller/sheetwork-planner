defmodule Sheetwork.Repo.Migrations.AddRoutineTemplateSnapshots do
  use Ecto.Migration

  def up do
    create table(:routine_template_snapshots) do
      add :valid_from, :date, null: false
      add :snapshot, {:array, :map}, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:routine_template_snapshots, [:valid_from])
  end

  def down do
    drop table(:routine_template_snapshots)
  end
end
