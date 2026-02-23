defmodule Sheetwork.Repo.Migrations.CreateRoutineTagJoins do
  use Ecto.Migration

  def change do
    create table(:routine_only_tags, primary_key: false) do
      add :routine_id, references(:routines, on_delete: :delete_all), null: false
      add :tag_id, references(:tags, on_delete: :delete_all), null: false
    end

    create unique_index(:routine_only_tags, [:routine_id, :tag_id])

    create table(:routine_except_tags, primary_key: false) do
      add :routine_id, references(:routines, on_delete: :delete_all), null: false
      add :tag_id, references(:tags, on_delete: :delete_all), null: false
    end

    create unique_index(:routine_except_tags, [:routine_id, :tag_id])
  end
end
