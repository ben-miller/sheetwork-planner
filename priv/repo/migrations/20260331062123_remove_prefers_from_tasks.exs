defmodule Sheetwork.Repo.Migrations.RemovePrefersFromTasks do
  use Ecto.Migration

  def change do
    alter table(:tasks) do
      remove :prefers, {:array, :string}, default: []
    end
  end
end
