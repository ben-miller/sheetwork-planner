defmodule Sheetwork.Repo.Migrations.RenameNamedListsToInsertions do
  use Ecto.Migration

  def change do
    rename table(:named_list_items), to: table(:insertion_items)
    rename table(:named_lists), to: table(:insertions)
    rename table(:insertion_items), :named_list_id, to: :insertion_id
  end
end
