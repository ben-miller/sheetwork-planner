defmodule Sheetwork.Repo.Migrations.CreateDefaultDayTags do
  use Ecto.Migration

  def change do
    create table(:default_day_tags, primary_key: false) do
      add :day_of_week, :integer, null: false
      add :tag_name,    :string,  null: false
    end

    create unique_index(:default_day_tags, [:day_of_week, :tag_name])
    create index(:default_day_tags, [:day_of_week])
  end
end
