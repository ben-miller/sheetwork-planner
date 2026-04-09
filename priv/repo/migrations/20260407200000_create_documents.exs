defmodule Sheetwork.Repo.Migrations.CreateDocuments do
  use Ecto.Migration

  def change do
    create table(:documents) do
      add :slug, :string, null: false
      add :title, :string, null: false
      add :category, :string
      add :yaml_content, :text, null: false, default: ""
      timestamps(type: :utc_datetime)
    end

    create unique_index(:documents, [:slug])
  end
end
