defmodule Sheetwork.Repo.Migrations.AddOffersAndTargetToSlotTracks do
  use Ecto.Migration

  def change do
    alter table(:slot_tracks) do
      add :offers, {:array, :string}, null: false, default: []
      add :target, :string, null: true
    end
  end
end
