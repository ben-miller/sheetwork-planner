defmodule Sheetwork.Repo.Migrations.AddTimesToInsertionItems do
  use Ecto.Migration

  def change do
    alter table(:insertion_items) do
      add :start_time, :string
      add :end_time,   :string
    end
  end
end
