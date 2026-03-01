defmodule Sheetwork.Repo.Migrations.AddWeekSlots do
  use Ecto.Migration

  def up do
    alter table(:checklist_items) do
      add :tags, {:array, :map}, null: false, default: []
      add :short_name, :string
    end

    create table(:week_slots) do
      add :week_id, references(:weeks, on_delete: :delete_all), null: false
      add :slot_type, :string, null: false
      add :position, :integer, null: false

      timestamps(type: :utc_datetime)
    end

    create index(:week_slots, [:week_id])

    create table(:week_slot_items) do
      add :week_slot_id, references(:week_slots, on_delete: :delete_all), null: false
      add :position, :integer, null: false
      add :text, :string
      add :short_name, :string
      add :tags, {:array, :map}, null: false, default: []

      timestamps(type: :utc_datetime)
    end

    create index(:week_slot_items, [:week_slot_id])
  end

  def down do
    drop table(:week_slot_items)
    drop table(:week_slots)

    alter table(:checklist_items) do
      remove :tags
      remove :short_name
    end
  end
end
