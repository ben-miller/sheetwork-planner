defmodule Sheetwork.Repo.Migrations.AddDefaultQuote do
  use Ecto.Migration

  def change do
    create table(:default_quote, primary_key: false) do
      add :text,   :text
      add :author, :string
    end
  end
end
