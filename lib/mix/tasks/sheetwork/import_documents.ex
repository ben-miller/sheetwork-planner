defmodule Mix.Tasks.Sheetwork.ImportDocuments do
  @moduledoc """
  Import YAML documents from the worksheets repo into the documents table.

      mix sheetwork.import_documents /path/to/worksheets

  Walks `<worksheets_root>/worksheets/` and imports every `.yml` file.
  Skips files with `template: weekly` and any parse errors.

  Uses the directory name as `category` and the filename (without `.yml`) as
  `slug`. Sets `title` from the YAML `title` field (falls back to the slug).

  Existing documents with the same slug are skipped (no overwrite).
  """

  use Mix.Task

  @shortdoc "Import YAML docs from the worksheets repo"

  @impl Mix.Task
  def run([root]) do
    Mix.Task.run("app.start")

    worksheets_dir = Path.join(root, "worksheets")

    unless File.dir?(worksheets_dir) do
      Mix.raise("Expected a worksheets/ directory at #{worksheets_dir}")
    end

    results =
      Path.wildcard(Path.join(worksheets_dir, "**/*.yml"))
      |> Enum.map(&import_file(&1, worksheets_dir))

    imported = Enum.count(results, &(&1 == :imported))
    skipped  = Enum.count(results, &(&1 == :skipped))
    errors   = Enum.count(results, &(&1 == :error))

    Mix.shell().info("Done. imported=#{imported} skipped=#{skipped} errors=#{errors}")
  end

  def run(_), do: Mix.raise("Usage: mix sheetwork.import_documents <worksheets_root>")

  defp import_file(path, worksheets_dir) do
    with {:ok, yaml_content} <- File.read(path),
         {:ok, parsed} <- YamlElixir.read_from_string(yaml_content),
         :basic <- check_template(path, parsed) do
      upsert(path, worksheets_dir, yaml_content, parsed)
    else
      {:error, reason} ->
        Mix.shell().error("  error #{path}: #{inspect(reason)}")
        :error
      :weekly ->
        :skipped
    end
  end

  defp check_template(path, parsed) do
    case Map.get(parsed, "template", "basic") do
      "weekly" ->
        Mix.shell().info("  skip (weekly) #{Path.basename(path)}")
        :weekly
      _ ->
        :basic
    end
  end

  defp upsert(path, worksheets_dir, yaml_content, parsed) do
    alias Sheetwork.Repo
    alias Sheetwork.Schema.Document

    rel      = Path.relative_to(path, worksheets_dir)
    parts    = Path.split(rel)
    category = if length(parts) > 1, do: List.first(parts), else: nil
    slug     = Path.basename(rel, ".yml")
    title    = Map.get(parsed, "title") || slug

    case Repo.get_by(Document, slug: slug) do
      nil ->
        case %Document{}
             |> Document.changeset(%{slug: slug, title: title, category: category, yaml_content: yaml_content})
             |> Repo.insert() do
          {:ok, _} ->
            Mix.shell().info("  imported #{slug} (#{category})")
            :imported
          {:error, cs} ->
            Mix.shell().error("  failed #{slug}: #{inspect(cs.errors)}")
            :error
        end

      _existing ->
        Mix.shell().info("  exists #{slug} — skipping")
        :skipped
    end
  end
end
