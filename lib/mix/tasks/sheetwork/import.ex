defmodule Mix.Tasks.Sheetwork.Import do
  use Mix.Task

  @shortdoc "Import weekly YAML files into the database (currently disabled)"

  @moduledoc """
  Imports every weekly worksheet YAML file into the database.

      mix sheetwork.import

  Currently disabled — weekly instances are now created via WeekFactory / admin UI.
  To re-enable, uncomment the call to import_all/0 in run/1.
  """

  @impl Mix.Task
  def run(_args) do
    Mix.shell().error("mix sheetwork.import is currently disabled. Use the admin UI or WeekFactory.create/1 to create weeks.")
    # import_all()
  end

  @compile {:nowarn_unused_function, import_all: 0}
  defp import_all do
    Mix.Task.run("app.start")

    ws = Application.fetch_env!(:sheetwork, :worksheets_path)
    weekly_dir = Path.join([ws, "worksheets", "weekly"])

    unless File.dir?(weekly_dir) do
      Mix.raise("weekly dir not found: #{weekly_dir}")
    end

    Path.wildcard(Path.join(weekly_dir, "week-*.yml"))
    |> Enum.sort()
    |> Enum.each(fn path ->
      basename = Path.basename(path, ".yml")
      Mix.shell().info("Importing #{basename}...")

      case Sheetwork.Importer.import_weekly(path, root_dir: ws) do
        {:ok, _} -> Mix.shell().info("  ok")
        {:error, e} -> Mix.shell().error("  failed: #{inspect(e)}")
      end
    end)

    Mix.shell().info("Done.")
  end
end
