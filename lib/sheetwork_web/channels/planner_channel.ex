defmodule SheetworkWeb.PlannerChannel do
  use SheetworkWeb, :channel

  import Ecto.Query

  alias Sheetwork.Repo
  alias Sheetwork.Importer
  alias Sheetwork.Schema.{Day, Task, Tag, Week, Quote}
  alias SheetworkWeb.WeekSerializer

  @implicit_tags %{
    1 => ~w[mon weekday],
    2 => ~w[tue weekday],
    3 => ~w[wed weekday],
    4 => ~w[thu weekday],
    5 => ~w[fri weekday],
    6 => ~w[sat weekend],
    7 => ~w[sun weekend]
  }

  @impl true
  def join("planner:" <> start_date, _params, socket) do
    debug = Application.get_env(:sheetwork, :dnd_debug, false)
    {:ok, %{debug: debug}, assign(socket, :start_date, start_date)}
  end

  # ── move_task ─────────────────────────────────────────────────────────────────
  # Payload: %{"task_id" => id, "dst_container_id" => id, "position" => int}

  @impl true
  def handle_in("move_task", %{"task_id" => task_id, "dst_container_id" => dst_container_id, "position" => position}, socket)
      when is_integer(dst_container_id) and dst_container_id > 0 do
    with {:ok, task} <- fetch_task(task_id),
         {:ok, _} <- move_and_reorder(task, dst_container_id, position) do
      broadcast_and_reply(socket)
    else
      {:error, reason} -> {:reply, {:error, %{reason: inspect(reason)}}, socket}
    end
  end

  def handle_in("move_task", _payload, socket) do
    {:reply, {:error, %{reason: "invalid container_id"}}, socket}
  end

  # ── update_day_tags ───────────────────────────────────────────────────────────
  # Payload: %{"day_id" => id, "tags" => ["class", "night-out"]}

  def handle_in("update_day_tags", %{"day_id" => day_id, "tags" => tag_names}, socket) do
    day = Repo.get!(Day, day_id)
    implicit = Map.get(@implicit_tags, day.day_of_week, [])
    custom = Enum.reject(tag_names, &(&1 in implicit))
    all_tag_names = implicit ++ custom

    Repo.transaction(fn ->
      # Upsert tags
      now = DateTime.utc_now() |> DateTime.truncate(:second)
      tag_rows = Enum.map(all_tag_names, fn name ->
        label = name |> String.split("-") |> Enum.map(&String.capitalize/1) |> Enum.join(" ")
        %{name: name, label: label, inserted_at: now, updated_at: now}
      end)

      if tag_rows != [] do
        Repo.insert_all(Tag, tag_rows,
          on_conflict: {:replace, [:label, :updated_at]},
          conflict_target: :name
        )
      end

      tags = Repo.all(from t in Tag, where: t.name in ^all_tag_names)
      tag_map = Map.new(tags, &{&1.name, &1})

      Repo.delete_all(from dt in "day_tags", where: dt.day_id == ^day_id)

      new_rows = Enum.map(all_tag_names, &%{day_id: day_id, tag_id: tag_map[&1].id})
      if new_rows != [], do: Repo.insert_all("day_tags", new_rows)
    end)

    broadcast_and_reply(socket)
  end

  # ── update_day_offers ─────────────────────────────────────────────────────────
  # Payload: %{"day_id" => id, "offers" => ["morning", "in-kichijoji"]}

  def handle_in("update_day_offers", %{"day_id" => day_id, "offers" => offers}, socket) do
    day = Repo.get!(Day, day_id)
    {:ok, _} = day |> Ecto.Changeset.change(day_offers: offers) |> Repo.update()
    broadcast_and_reply(socket)
  end

  # ── update_quote ──────────────────────────────────────────────────────────────
  # Payload: %{"text" => string, "author" => string | nil}

  def handle_in("update_quote", %{"text" => text} = payload, socket) do
    author = Map.get(payload, "author")
    week = Repo.get_by!(Week, start_date: Date.from_iso8601!(socket.assigns.start_date))

    Repo.transaction(fn ->
      Repo.delete_all(from q in Quote, where: q.week_id == ^week.id)
      if text && text != "" do
        Repo.insert!(%Quote{week_id: week.id, text: text, author: author})
      end
    end)

    broadcast_and_reply(socket)
  end

  def handle_in("log", %{"msg" => msg}, socket) do
    require Logger
    Logger.debug("[planner-fe] #{msg}")
    {:noreply, socket}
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

  def handle_in("add_task", %{"container_id" => container_id, "text" => text} = params, socket) do
    requires = Map.get(params, "requires", nil)
    max_key = Repo.one(from t in Task, where: t.container_id == ^container_id and is_nil(t.parent_id), select: max(t.order_key))
    next_pos = if max_key, do: String.to_integer(max_key) + 1, else: 1
    order_key = Importer.order_key(next_pos)

    case Repo.insert(%Task{
      kind: :item,
      text: text,
      container_id: container_id,
      order_key: order_key,
      satisfies: [],
      applies: [],
      requires: requires,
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
      attrs = Map.take(payload, ["text", "satisfies", "applies", "requires", "prefers"])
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
    Phoenix.PubSub.broadcast(Sheetwork.PubSub, "worksheets:changed", %{path: socket.assigns.start_date})
    {:reply, {:ok, payload}, socket}
  end

  # Move task to dst_container at position (1-based), then rewrite all order_keys.
  # Uses a two-phase update to avoid unique constraint violations:
  # Phase 1: offset existing keys by +100000 (clears the 000001-000999 range)
  # Phase 2: assign final sequential keys into the now-clear range
  defp move_and_reorder(task, dst_container_id, position) do
    Repo.transaction(fn ->
      # Phase 1: offset all existing tasks in destination (except the moved task)
      Repo.update_all(
        from(t in Task,
          where: t.container_id == ^dst_container_id and is_nil(t.parent_id) and t.id != ^task.id,
          update: [set: [order_key: fragment("(order_key::integer + 100000)::varchar")]]),
        []
      )

      # Move the task with a safe key below the offset range
      {:ok, task} =
        task
        |> Ecto.Changeset.change(container_id: dst_container_id, order_key: "000000")
        |> Repo.update()

      # Fetch others in their new (offset) order
      others =
        Repo.all(
          from t in Task,
            where: t.container_id == ^dst_container_id and is_nil(t.parent_id) and t.id != ^task.id,
            order_by: t.order_key
        )

      pos = position |> max(1) |> min(length(others) + 1)
      ordered = List.insert_at(others, pos - 1, task)

      # Phase 2: assign final sequential keys (all < 100001, so no conflict with offset keys)
      Enum.each(Enum.with_index(ordered, 1), fn {t, i} ->
        Repo.update_all(from(tt in Task, where: tt.id == ^t.id), set: [order_key: Importer.order_key(i)])
      end)

      task
    end)
  end
end
