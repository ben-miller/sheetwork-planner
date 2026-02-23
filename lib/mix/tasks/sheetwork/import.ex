defmodule Mix.Tasks.Sheetwork.Import do
  use Mix.Task

  @shortdoc "Import all weekly YAML files into the database"

  @moduledoc """
  Imports every weekly worksheet YAML file into the database.

      mix sheetwork.import
  """

  @impl Mix.Task
  def run(_args) do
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
