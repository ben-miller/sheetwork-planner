defmodule Sheetwork.Repo.Migrations.AddRoutineTaskKind do
  use Ecto.Migration

  def change do
    # Add separator to tasks (used by :hint_block routine-tasks)
    alter table(:tasks) do
      add :separator, :string
    end

    # Singleton table: one row points to the container holding all routine-tasks
    create table(:routine_template) do
      add :container_id, references(:containers, on_delete: :delete_all), null: false
      timestamps(type: :utc_datetime)
    end
  end
end
