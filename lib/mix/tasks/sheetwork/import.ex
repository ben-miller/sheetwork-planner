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
  end
end
