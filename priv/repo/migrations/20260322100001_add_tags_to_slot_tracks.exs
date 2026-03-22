defmodule Sheetwork.Repo.Migrations.AddTagsToSlotTracks do
  use Ecto.Migration

  def change do
    alter table(:slot_tracks) do
      add :tags, {:array, :string}, null: false, default: []
    end
  end
end
