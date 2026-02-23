defmodule Sheetwork.Repo.Migrations.CreateHintExceptTags do
  use Ecto.Migration

  def change do
    create table(:hint_except_tags, primary_key: false) do
      add :hint_id, references(:hints, on_delete: :delete_all), null: false
      add :tag_id, references(:tags, on_delete: :delete_all), null: false
    end

    create index(:hint_except_tags, [:hint_id])
    create index(:hint_except_tags, [:tag_id])
  end
end
