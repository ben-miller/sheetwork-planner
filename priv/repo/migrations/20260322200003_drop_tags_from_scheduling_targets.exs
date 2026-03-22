defmodule Sheetwork.Repo.Migrations.DropTagsFromSchedulingTargets do
  use Ecto.Migration

  def up do
    alter table(:scheduling_targets) do
      remove :tags
    end
  end

  def down do
    alter table(:scheduling_targets) do
      add :tags, {:array, :string}, null: false, default: []
    end
  end
end
