defmodule Sheetwork.Repo.Migrations.SeedBaselineRoutineTemplateSnapshot do
  use Ecto.Migration

  def up do
    # Seed a baseline snapshot at 2020-01-01 with the current live template so
    # past days always have an applicable snapshot and don't fall through to the
    # live (potentially newer) template. Only inserts if no earlier snapshot exists.
    #
    # Skip gracefully if the snapshots table or containers columns don't exist yet
    # (can happen when running all migrations from scratch on a new DB).
    snapshots_exist =
      Ecto.Adapters.SQL.query!(
        Sheetwork.Repo,
        "SELECT 1 FROM information_schema.tables WHERE table_name = 'routine_template_snapshots' AND table_schema = 'public'",
        []
      ).num_rows > 0

    columns_exist =
      Ecto.Adapters.SQL.query!(
        Sheetwork.Repo,
        "SELECT 1 FROM information_schema.columns WHERE table_name = 'containers' AND column_name = 'slot_track_id' AND table_schema = 'public'",
        []
      ).num_rows > 0

    if snapshots_exist and columns_exist do
      Sheetwork.TemplateRoutines.Snapshots.seed_baseline()
    end
  end

  def down do
    execute("DELETE FROM routine_template_snapshots WHERE valid_from = '2020-01-01'")
  end
end
