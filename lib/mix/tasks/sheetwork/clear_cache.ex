defmodule Mix.Tasks.Sheetwork.ClearCache do
  @moduledoc "Mix task that clears the PDF render cache from both ETS and the database."

  use Mix.Task

  @shortdoc "Clear the PDF cache from ETS and Postgres"

  def run(_) do
    Mix.Task.run("app.start")
    Sheetwork.PdfWorker.clear_cache()
    Mix.shell().info("PDF cache cleared.")
  end
end
