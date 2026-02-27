defmodule Sheetwork.Repo.Migrations.UnifyInsertionItemsIntoChecklistItems do
  use Ecto.Migration

  def up do
    alter table(:checklist_items) do
      add :insertion_id, references(:insertions, on_delete: :delete_all), null: true
      modify :section_id, references(:sections, on_delete: :delete_all), null: true, from: references(:sections, on_delete: :delete_all)
    end

    create index(:checklist_items, [:insertion_id])

    execute """
    INSERT INTO checklist_items
      (position, type, text, important, appointment, core_task, highlight, insertion_id, inserted_at, updated_at)
    SELECT position, 'item', text, important, appointment, core_task, highlight, insertion_id,
           inserted_at, updated_at
    FROM insertion_items
    """

    drop table(:insertion_items)
  end

  def down do
    create table(:insertion_items) do
      add :position, :integer, null: false
      add :text, :string
      add :important, :boolean, null: false, default: false
      add :appointment, :boolean, null: false, default: false
      add :core_task, :boolean, null: false, default: false
      add :highlight, :boolean, null: false, default: false
      add :start_time, :string
      add :end_time, :string
      add :insertion_id, references(:insertions, on_delete: :delete_all), null: false

      timestamps(type: :utc_datetime)
    end

    execute """
    INSERT INTO insertion_items
      (position, text, important, appointment, core_task, highlight, insertion_id, inserted_at, updated_at)
    SELECT position, text, important, appointment, core_task, highlight, insertion_id,
           inserted_at, updated_at
    FROM checklist_items
    WHERE insertion_id IS NOT NULL
    """

    execute "DELETE FROM checklist_items WHERE insertion_id IS NOT NULL"

    drop index(:checklist_items, [:insertion_id])

    alter table(:checklist_items) do
      remove :insertion_id
      modify :section_id, references(:sections, on_delete: :delete_all), null: false, from: references(:sections, on_delete: :delete_all)
    end
  end
end
