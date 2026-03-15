defmodule Sheetwork.Repo.Migrations.RenameTaskTagsToSatisfiesAddApplies do
  use Ecto.Migration

  def change do
    rename table(:tasks), :tags, to: :satisfies

    alter table(:tasks) do
      add :applies, {:array, :string}, default: [], null: false
    end
  end
end
