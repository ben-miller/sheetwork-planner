defmodule Sheetwork.Repo.Migrations.AddKindAndSeparatorToRoutines do
  use Ecto.Migration

  def change do
    alter table(:routines) do
      add :kind, :string, default: "routine", null: false
      add :separator, :string
    end
  end
end
