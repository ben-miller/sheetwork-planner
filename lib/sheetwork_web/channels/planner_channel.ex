defmodule SheetworkWeb.PlannerChannel do
  use SheetworkWeb, :channel

  import Ecto.Query

  alias Sheetwork.Repo
  alias Sheetwork.Importer
  alias Sheetwork.Schema.Task
  alias SheetworkWeb.WeekSerializer

  @impl true
  def join("planner:" <> start_date, _params, socket) do
    {:ok, assign(socket, :start_date, start_date)}
  end

  # ── move_task ─────────────────────────────────────────────────────────────────
  # Payload: %{"task_id" => id, "dst_container_id" => id, "position" => int}

  @impl true
  def handle_in("move_task", %{"task_id" => task_id, "dst_container_id" => dst_container_id, "position" => position}, socket)
      when is_integer(dst_container_id) and dst_container_id > 0 do
    with {:ok, task} <- fetch_task(task_id),
         order_key = next_order_key(dst_container_id, position),
         {:ok, _} <- task |> Ecto.Changeset.change(container_id: dst_container_id, order_key: order_key) |> Repo.update() do
      broadcast_and_reply(socket)
    else
      {:error, reason} -> {:reply, {:error, %{reason: inspect(reason)}}, socket}
    end
  end

  def handle_in("move_task", _payload, socket) do
    {:reply, {:error, %{reason: "invalid container_id"}}, socket}
  end

  # ── delete_task ───────────────────────────────────────────────────────────────
  # Payload: %{"task_id" => id}

  def handle_in("delete_task", %{"task_id" => task_id}, socket) do
    with {:ok, task} <- fetch_task(task_id),
         {:ok, _} <- Repo.delete(task) do
      broadcast_and_reply(socket)
    else
      {:error, reason} -> {:reply, {:error, %{reason: inspect(reason)}}, socket}
    end
  end

  # ── add_task ──────────────────────────────────────────────────────────────────
  # Payload: %{"container_id" => id, "text" => string}

  def handle_in("add_task", %{"container_id" => container_id, "text" => text}, socket) do
    order_key = next_order_key(container_id, :end)

    case Repo.insert(%Task{
      kind: :item,
      text: text,
      container_id: container_id,
      order_key: order_key,
      tags: [],
      requires: [],
      prefers: [],
      only_tags: [],
      except_tags: [],
      only_insert: []
    }) do
      {:ok, _task} -> broadcast_and_reply(socket)
      {:error, reason} -> {:reply, {:error, %{reason: inspect(reason)}}, socket}
    end
  end

  # ── update_task ───────────────────────────────────────────────────────────────
  # Payload: %{"task_id" => id, "text" => _, "tags" => _, "requires" => _, "prefers" => _}

  def handle_in("update_task", %{"task_id" => task_id} = payload, socket) do
    with {:ok, task} <- fetch_task(task_id) do
      attrs = Map.take(payload, ["text", "tags", "requires", "prefers"])
             |> Map.new(fn {k, v} -> {String.to_existing_atom(k), v} end)

      case task |> Ecto.Changeset.change(attrs) |> Repo.update() do
        {:ok, _} -> broadcast_and_reply(socket)
        {:error, reason} -> {:reply, {:error, %{reason: inspect(reason)}}, socket}
      end
    else
      {:error, reason} -> {:reply, {:error, %{reason: inspect(reason)}}, socket}
    end
  end

  # ── Helpers ───────────────────────────────────────────────────────────────────

  defp fetch_task(id) do
    case Repo.get(Task, id) do
      nil -> {:error, :not_found}
      task -> {:ok, task}
    end
  end

  defp broadcast_and_reply(socket) do
    week = WeekSerializer.load_week(socket.assigns.start_date)
    payload = %{week: WeekSerializer.week_json(week)}
    broadcast!(socket, "week_updated", payload)
    {:reply, {:ok, payload}, socket}
  end

  # Returns an order_key that places the task at the given position (1-based) within the container.
  # Pass :end to append after all existing tasks.
  defp next_order_key(container_id, :end) do
    count = Repo.one(from t in Task, where: t.container_id == ^container_id and is_nil(t.parent_id), select: count(t.id))
    Importer.order_key(count + 1)
  end

  defp next_order_key(_container_id, position) when is_integer(position) and position >= 1 do
    Importer.order_key(position)
  end

  defp next_order_key(container_id, _), do: next_order_key(container_id, :end)
end
