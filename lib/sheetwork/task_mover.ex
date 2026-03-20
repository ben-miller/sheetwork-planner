defmodule Sheetwork.TaskMover do
  @moduledoc """
  Moves a task to a destination container at a given position,
  rewriting all order_keys in that container.
  """

  import Ecto.Query

  alias Sheetwork.Repo
  alias Sheetwork.Importer
  alias Sheetwork.Schema.Task

  @doc """
  Move `task` into `dst_container_id` at `position` (1-based).

  Uses a two-phase order_key rewrite to avoid unique constraint violations:
  - Phase 1: offset existing keys by +100000
  - Phase 2: assign final sequential keys
  """
  def move_and_reorder(%Task{} = task, dst_container_id, position) do
    Repo.transaction(fn ->
      Repo.update_all(
        from(t in Task,
          where: t.container_id == ^dst_container_id and is_nil(t.parent_id) and t.id != ^task.id,
          update: [set: [order_key: fragment("(order_key::integer + 100000)::varchar")]]),
        []
      )

      {:ok, task} =
        task
        |> Ecto.Changeset.change(container_id: dst_container_id, order_key: "000000")
        |> Repo.update()

      others =
        Repo.all(
          from t in Task,
            where: t.container_id == ^dst_container_id and is_nil(t.parent_id) and t.id != ^task.id,
            order_by: t.order_key
        )

      pos = position |> max(1) |> min(length(others) + 1)
      ordered = List.insert_at(others, pos - 1, task)

      Enum.each(Enum.with_index(ordered, 1), fn {t, i} ->
        Repo.update_all(from(tt in Task, where: tt.id == ^t.id), set: [order_key: Importer.order_key(i)])
      end)

      task
    end)
  end
end
