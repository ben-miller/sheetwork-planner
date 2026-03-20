defmodule Sheetwork.Repo.Migrations.SeedBaselineRoutineTemplateSnapshot do
  use Ecto.Migration

  def up do
    # Seed a baseline snapshot at 2020-01-01 with the current live template so
    # past days always have an applicable snapshot and don't fall through to the
    # live (potentially newer) template. Only inserts if no earlier snapshot exists.
    Sheetwork.TemplateRoutines.Snapshots.seed_baseline()
  end

  def down do
    execute("DELETE FROM routine_template_snapshots WHERE valid_from = '2020-01-01'")
  end
end
