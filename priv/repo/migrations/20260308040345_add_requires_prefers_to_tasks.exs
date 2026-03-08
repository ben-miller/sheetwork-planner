defmodule Sheetwork.Repo.Migrations.AddRequiresPrefersToTasks do
  use Ecto.Migration

  def change do
    alter table(:tasks) do
      add :requires, {:array, :string}, default: [], null: false
      add :prefers,  {:array, :string}, default: [], null: false
    end
  end
end
