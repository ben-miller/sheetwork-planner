defmodule Sheetwork.Repo.Migrations.DropLabelFromTags do
  use Ecto.Migration

  def change do
    alter table(:tags) do
      remove :label, :string, null: false
    end
  end
end
