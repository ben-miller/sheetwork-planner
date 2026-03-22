defmodule Sheetwork.Repo.Migrations.RemoveImportantFromSchedulingTargets do
  use Ecto.Migration

  def up do
    alter table(:scheduling_targets) do
      remove :important
    end
  end

  def down do
    alter table(:scheduling_targets) do
      add :important, :boolean, null: false, default: false
    end
  end
end
