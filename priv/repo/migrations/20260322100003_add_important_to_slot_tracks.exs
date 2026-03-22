defmodule Sheetwork.Repo.Migrations.AddImportantToSlotTracks do
  use Ecto.Migration

  def change do
    alter table(:slot_tracks) do
      add :important, :boolean, null: false, default: false
    end
  end
end
