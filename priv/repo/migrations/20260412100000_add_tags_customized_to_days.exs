defmodule Sheetwork.Repo.Migrations.AddTagsCustomizedToDays do
  use Ecto.Migration

  def change do
    alter table(:days) do
      add :tags_customized, :boolean, null: false, default: false
    end
  end
end
