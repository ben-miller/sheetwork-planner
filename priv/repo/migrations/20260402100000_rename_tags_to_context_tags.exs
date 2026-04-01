defmodule Sheetwork.Repo.Migrations.RenameTagsToContextTags do
  use Ecto.Migration

  def change do
    rename table(:tags), to: table(:context_tags)
    rename table(:day_tags), to: table(:day_context_tags)
    rename table(:day_context_tags), :tag_id, to: :context_tag_id
  end
end
