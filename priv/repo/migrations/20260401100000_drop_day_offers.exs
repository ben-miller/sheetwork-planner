defmodule Sheetwork.Repo.Migrations.DropDayOffers do
  use Ecto.Migration

  def change do
    alter table(:days) do
      remove :day_offers, {:array, :string}, default: []
    end
  end
end
