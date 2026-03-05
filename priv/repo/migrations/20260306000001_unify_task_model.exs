defmodule Sheetwork.Repo.Migrations.UnifyTaskModel do
  use Ecto.Migration

  def up do
    # ── Drop old tables (in dependency order) ───────────────────────────────

    # checklist_items has a self-referential parent_id FK — drop it first
    drop table(:checklist_items)
    drop table(:hints)
    drop table(:week_slot_items)
    drop table(:sections)

    # ── Create containers ────────────────────────────────────────────────────

    create table(:containers) do
      add :kind, :string, null: false
      add :name, :string

      timestamps(type: :utc_datetime)
    end

    # ── Wipe existing data (all seeded from YAML, safe to clear) ─────────────
    # Must happen before adding NOT NULL container_id columns.

    execute "TRUNCATE TABLE week_slots CASCADE"
    execute "TRUNCATE TABLE routines CASCADE"
    execute "TRUNCATE TABLE insertions CASCADE"

    # ── Add container_id to source entities ──────────────────────────────────

    alter table(:routines) do
      add :container_id, references(:containers, on_delete: :delete_all), null: false
    end

    alter table(:insertions) do
      add :container_id, references(:containers, on_delete: :delete_all), null: false
    end

    alter table(:week_slots) do
      add :container_id, references(:containers, on_delete: :delete_all), null: false
    end

    create index(:routines, [:container_id])
    create index(:insertions, [:container_id])
    create index(:week_slots, [:container_id])

    # ── Create tasks ─────────────────────────────────────────────────────────

    create table(:tasks) do
      add :kind,         :string,  null: false
      add :text,         :string
      add :container_id, references(:containers, on_delete: :delete_all), null: false
      add :parent_id,    references(:tasks,      on_delete: :delete_all)
      add :order_key,    :string,  null: false

      add :important,    :boolean, null: false, default: false
      add :appointment,  :boolean, null: false, default: false
      add :core_task,    :boolean, null: false, default: false
      add :highlight,    :boolean, null: false, default: false

      add :only_insert,  {:array, :string}, null: false, default: []
      add :only_tags,    {:array, :string}, null: false, default: []
      add :except_tags,  {:array, :string}, null: false, default: []

      add :tags,         {:array, :string}, null: false, default: []
      add :short_name,   :string
      add :slot_name,    :string

      timestamps(type: :utc_datetime)
    end

    create index(:tasks, [:container_id])
    create index(:tasks, [:parent_id])
    create index(:tasks, [:container_id, :order_key])
  end

  def down do
    raise "Irreversible migration — re-import from YAML to restore"
  end
end
