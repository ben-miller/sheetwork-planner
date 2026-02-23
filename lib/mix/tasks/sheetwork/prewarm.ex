defmodule Mix.Tasks.Sheetwork.Prewarm do
  use Mix.Task

  @shortdoc "Pre-render all weekly worksheets into the Postgres PDF cache"

  @moduledoc """
  Renders every weekly worksheet YAML file and stores the resulting PDF in
  Postgres so that server restarts load ETS instantly without NIF renders.

      mix sheetwork.prewarm            # skip already-cached weeks
      mix sheetwork.prewarm --force    # re-render everything
  """

  @impl Mix.Task
  def run(args) do
    Mix.Task.run("app.start")

    force = "--force" in args
    ws = Application.fetch_env!(:sheetwork, :worksheets_path)
    weekly_dir = Path.join([ws, "worksheets", "weekly"])

    unless File.dir?(weekly_dir) do
      Mix.raise("weekly dir not found: #{weekly_dir}")
    end

    import Ecto.Query
    alias Sheetwork.{Repo, Schema.Week}

    cached =
      if force do
        MapSet.new()
      else
        Repo.all(from w in Week, where: not is_nil(w.pdf_bytes), select: w.start_date)
        |> MapSet.new(&Date.to_iso8601/1)
      end

    yamls =
      Path.wildcard(Path.join(weekly_dir, "week-*.yml"))
      |> Enum.sort()

    if yamls == [] do
      Mix.shell().info("No weekly YAML files found in #{weekly_dir}")
    end

    Enum.each(yamls, fn path ->
      basename = Path.basename(path, ".yml")
      date_str = String.replace_prefix(basename, "week-", "")

      if MapSet.member?(cached, date_str) do
        Mix.shell().info("#{basename}  (cached, skipping)")
      else
        Mix.shell().info("Rendering #{basename}...")
        {:ok, date} = Date.from_iso8601(date_str)
        doc = Sheetwork.Doc.Builder.from_yaml_file(path, root_dir: ws)
        pdf = Sheetwork.Pdf.render(doc)
        now = DateTime.utc_now() |> DateTime.truncate(:second)

        Repo.update_all(
          from(w in Week, where: w.start_date == ^date),
          set: [pdf_bytes: pdf, pdf_cached_at: now, updated_at: now]
        )

        Mix.shell().info("  done")
      end
    end)

    Mix.shell().info("Prewarm complete.")
  end
end
