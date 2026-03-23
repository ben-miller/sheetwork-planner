defmodule Sheetwork.Repo.Migrations.AddHideWhenEmptyToTasks do
  use Ecto.Migration

  def change do
    alter table(:tasks) do
      add :hide_when_empty, :boolean, default: false, null: false
    end
  end
end
