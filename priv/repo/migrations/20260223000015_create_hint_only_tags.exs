defmodule Sheetwork.Repo.Migrations.CreateHintOnlyTags do
  use Ecto.Migration

  def change do
    create table(:hint_only_tags, primary_key: false) do
      add :hint_id, references(:hints, on_delete: :delete_all), null: false
      add :tag_id, references(:tags, on_delete: :delete_all), null: false
    end

    create index(:hint_only_tags, [:hint_id])
    create index(:hint_only_tags, [:tag_id])
  end
end
