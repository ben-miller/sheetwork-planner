defmodule Sheetwork.Repo.Migrations.AddDayOffers do
  use Ecto.Migration

  def change do
    alter table(:days) do
      add :day_offers, {:array, :string}, default: [], null: false
    end
  end
end
