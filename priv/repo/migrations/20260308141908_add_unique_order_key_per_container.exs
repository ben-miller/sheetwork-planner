defmodule Sheetwork.Repo.Migrations.AddUniqueOrderKeyPerContainer do
  use Ecto.Migration

  def change do
    create_if_not_exists unique_index(:tasks, [:container_id, :order_key],
      where: "parent_id IS NULL",
      name: :tasks_container_id_order_key_index
    )
  end
end
