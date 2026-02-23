defmodule Sheetwork.Repo.Migrations.CreateDayTagsJoin do
  use Ecto.Migration

  def change do
    alter table(:days) do
      remove :tags
    end

    create table(:day_tags, primary_key: false) do
      add :day_id, references(:days, on_delete: :delete_all), null: false
      add :tag_id, references(:tags, on_delete: :delete_all), null: false
    end

    create index(:day_tags, [:day_id])
    create index(:day_tags, [:tag_id])
    create unique_index(:day_tags, [:day_id, :tag_id])
  end
end
