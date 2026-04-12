defmodule SheetworkWeb.PlannerChannel do
  @moduledoc "Phoenix channel handling real-time planner mutations (task moves, day tags, quotes, etc.) for a single week."

  use SheetworkWeb, :channel

  import Ecto.Query

  alias Sheetwork.Repo
  alias Sheetwork.TaskMover
  alias Sheetwork.Schema.{Day, Container, Task, ContextTag, Week, SlotTrack, AppSetting, DefaultDayTag}
  alias SheetworkWeb.WeekSerializer

  @doc "Join the planner channel for a given week start date, subscribing to worksheet change events."
  @impl true
  def join("planner:" <> start_date, _params, socket) do
    debug_level = load_debug_level()
    Phoenix.PubSub.subscribe(Sheetwork.PubSub, "worksheets:changed")
    {:ok, %{debug_level: debug_level}, socket |> assign(:start_date, start_date) |> assign(:debug_level, debug_level)}
  end

  # Push updated week data when the template or this week changes externally
  @impl true
  def handle_info(%{path: path}, socket) when is_binary(path) do
    if path == socket.assigns.start_date or path == "template" or path == "config" do
      week = WeekSerializer.load_week(socket.assigns.start_date)
      push(socket, "week_updated", %{week: WeekSerializer.week_json(week)})
    end
    {:noreply, socket}
  end

  def handle_info(_msg, socket), do: {:noreply, socket}

  # ── move_task ─────────────────────────────────────────────────────────────────
  # Payload: %{"task_id" => id, "dst_container_id" => id, "position" => int}

  @doc "Move a task to a new container at the specified position and broadcast the updated week to all clients."
  @impl true
  def handle_in("move_task", %{"task_id" => task_id, "dst_container_id" => dst_container_id, "position" => position}, socket)
      when is_integer(dst_container_id) and dst_container_id > 0 do
    with {:ok, task} <- fetch_task(task_id),
         {:ok, _} <- TaskMover.move_and_reorder(task, dst_container_id, position) do
      broadcast_and_reply(socket)
    else
      {:error, reason} -> error_reply(socket, "move_task", reason)
    end
  end

  def handle_in("move_task", _payload, socket) do
    {:reply, {:error, %{reason: "invalid container_id"}}, socket}
  end

  # ── update_day_tags ───────────────────────────────────────────────────────────
  # Payload: %{"day_id" => id, "tags" => ["class", "night-out"], "layout" => "pinned" | "crammed" | null}

  def handle_in("update_day_tags", %{"tags" => tag_names} = payload, socket) do
    Repo.transaction(fn ->
      now = DateTime.utc_now() |> DateTime.truncate(:second)

      day = case payload do
        %{"day_id" => id} -> Repo.get!(Day, id)
        %{"date" => date_str} -> materialize_day(Date.from_iso8601!(date_str), socket.assigns.start_date)
      end

      if tag_names != [] do
        Repo.insert_all(ContextTag,
          Enum.map(tag_names, &%{name: &1, inserted_at: now, updated_at: now}),
          on_conflict: {:replace, [:updated_at]},
          conflict_target: :name)
      end
      tags = Repo.all(from t in ContextTag, where: t.name in ^tag_names)
      tag_map = Map.new(tags, &{&1.name, &1})
      Repo.delete_all(from dt in "day_context_tags", where: dt.day_id == ^day.id)
      context_rows = Enum.map(tag_names, &%{day_id: day.id, context_tag_id: tag_map[&1].id})
      if context_rows != [], do: Repo.insert_all("day_context_tags", context_rows)

      changes = %{tags_customized: true}
      changes = case Map.fetch(payload, "layout") do
        {:ok, layout} -> Map.put(changes, :layout, layout)
        :error -> changes
      end
      day |> Ecto.Changeset.change(changes) |> Repo.update!()
    end)

    broadcast_and_reply(socket)
  end

  # ── reset_day_tags ────────────────────────────────────────────────────────────
  # Payload: %{"day_id" => id}

  def handle_in("reset_day_tags", %{"day_id" => day_id}, socket) do
    Repo.transaction(fn ->
      day = Repo.get!(Day, day_id)
      default_names = default_tags_for_dow(day.day_of_week)
      now = DateTime.utc_now() |> DateTime.truncate(:second)

      if default_names != [] do
        Repo.insert_all(ContextTag,
          Enum.map(default_names, &%{name: &1, inserted_at: now, updated_at: now}),
          on_conflict: {:replace, [:updated_at]},
          conflict_target: :name)
      end

      tags = Repo.all(from t in ContextTag, where: t.name in ^default_names)
      tag_map = Map.new(tags, &{&1.name, &1})
      Repo.delete_all(from dt in "day_context_tags", where: dt.day_id == ^day_id)
      context_rows = Enum.map(default_names, &%{day_id: day_id, context_tag_id: tag_map[&1].id})
      if context_rows != [], do: Repo.insert_all("day_context_tags", context_rows)

      day |> Ecto.Changeset.change(tags_customized: false) |> Repo.update!()
    end)

    broadcast_and_reply(socket)
  end

  # ── update_quote ──────────────────────────────────────────────────────────────
  # Payload: %{"text" => string, "author" => string | nil}

  def handle_in("update_quote", %{"text" => text} = payload, socket) do
    author = Map.get(payload, "author")
    week = Repo.get_by!(Week, start_date: Date.from_iso8601!(socket.assigns.start_date))

    new_meta =
      if text && text != "" do
        Map.put(week.meta || %{}, "quote", %{"text" => text, "author" => author})
      else
        Map.delete(week.meta || %{}, "quote")
      end

    week |> Ecto.Changeset.change(meta: new_meta) |> Repo.update!()

    broadcast_and_reply(socket)
  end

  def handle_in("log", %{"msg" => msg}, socket) do
    if socket.assigns[:debug_level] != "off" do
      IO.puts("\e[36m[fe] #{msg}\e[0m")
      File.write!("tmp/fe_debug.log", "[#{timestamp()}] #{msg}\n", [:append])
    end
    {:noreply, socket}
  end

  def handle_in("log_verbose", %{"msg" => msg}, socket) do
    if socket.assigns[:debug_level] == "verbose" do
      File.write!("tmp/fe_debug.log", "[#{timestamp()}] [v] #{msg}\n", [:append])
    end
    {:noreply, socket}
  end

  def handle_in("log_clear", _payload, socket) do
    if socket.assigns[:debug_level] != "off", do: File.write!("tmp/fe_debug.log", "")
    {:noreply, socket}
  end

  # ── move_task_to_date ─────────────────────────────────────────────────────────
  # Payload: %{"task_id" => id, "date" => "YYYY-MM-DD", "slot_name" => string, "position" => int}
  # Used when dropping into a virtual (un-persisted) day — materializes the day first.

  def handle_in("move_task_to_date", %{"task_id" => task_id, "date" => date_str, "slot_name" => slot_name, "position" => position}, socket) do
    with {:ok, task} <- fetch_task(task_id),
         {:ok, date} <- Date.from_iso8601(date_str) do
      day = materialize_day(date, socket.assigns.start_date)
      container_id = resolve_container(day, slot_name)
      with {:ok, _} <- TaskMover.move_and_reorder(task, container_id, position) do
        broadcast_and_reply(socket)
      else
        {:error, reason} -> error_reply(socket, "move_task_to_date", reason)
      end
    else
      {:error, reason} -> error_reply(socket, "move_task_to_date", reason)
    end
  end

  # ── delete_task ───────────────────────────────────────────────────────────────
  # Payload: %{"task_id" => id}

  def handle_in("delete_task", %{"task_id" => task_id}, socket) do
    with {:ok, task} <- fetch_task(task_id),
         {:ok, _} <- Repo.delete(task) do
      broadcast_and_reply(socket)
    else
      {:error, reason} -> error_reply(socket, "delete_task", reason)
    end
  end

  # ── add_task ──────────────────────────────────────────────────────────────────
  # Payload: %{"container_id" => id, "text" => string}

  def handle_in("add_task", %{"container_id" => container_id, "text" => text} = params, socket) do
    requires = Map.get(params, "requires", nil)
    max_key = Repo.one(from t in Task, where: t.container_id == ^container_id and is_nil(t.parent_id), select: max(t.order_key))
    next_pos = if max_key, do: String.to_integer(max_key) + 1, else: 1
    order_key = Task.order_key(next_pos)

    case Repo.insert(%Task{
      kind: :item,
      text: text,
      container_id: container_id,
      order_key: order_key,
      satisfies: [],
      applies: [],
      requires: requires,
      only_tags: [],
      except_tags: [],
      only_insert: []
    }) do
      {:ok, _task} -> broadcast_and_reply(socket)
      {:error, reason} -> error_reply(socket, "add_task", reason)
    end
  end

  # ── update_task ───────────────────────────────────────────────────────────────
  # Payload: %{"task_id" => id, "text" => _, "tags" => _, "requires" => _}

  def handle_in("update_task", %{"task_id" => task_id} = payload, socket) do
    case fetch_task(task_id) do
      {:ok, task} ->
        attrs = Map.take(payload, ["text", "satisfies", "applies", "requires", "important", "appointment"])
               |> Map.new(fn {k, v} -> {String.to_existing_atom(k), v} end)

        case task |> Ecto.Changeset.change(attrs) |> Repo.update() do
          {:ok, _} -> broadcast_and_reply(socket)
          {:error, reason} -> error_reply(socket, "update_task", reason)
        end

      {:error, reason} -> error_reply(socket, "update_task fetch", reason)
    end
  end

  # ── Helpers ───────────────────────────────────────────────────────────────────

  require Logger

  defp error_reply(socket, op, reason) do
    Logger.error("[PlannerChannel] #{op} failed: #{inspect(reason)}")
    {:reply, {:error, %{reason: "Internal error"}}, socket}
  end

  defp default_tags_for_dow(dow) do
    Repo.all(from d in DefaultDayTag, where: d.day_of_week == ^dow, select: d.tag_name)
  end

  defp load_debug_level do
    case Repo.get_by(AppSetting, key: "fe_debug_level") do
      %AppSetting{value: v} when v in ["normal", "verbose"] -> v
      _ -> "off"
    end
  end

  defp timestamp do
    DateTime.utc_now() |> DateTime.to_time() |> Time.to_string() |> binary_part(0, 12)
  end

  defp resolve_container(day, "day_inbox"), do: day.day_inbox_container_id
  defp resolve_container(day, "day_tags"), do: day.day_tags_container_id
  defp resolve_container(day, slot_name) do
    Repo.one!(from c in Container,
      join: st in SlotTrack, on: c.slot_track_id == st.id,
      where: c.day_id == ^day.id and st.name == ^slot_name,
      select: c.id)
  end

  defp fetch_task(id) do
    case Repo.get(Task, id) do
      nil -> {:error, :not_found}
      task -> {:ok, task}
    end
  end

  # Create a real DB day for a previously virtual day. Idempotent.
  defp materialize_day(%Date{} = date, start_date_str) do
    case Repo.get_by(Day, date: date) do
      %Day{} = day -> day
      nil ->
        week = Repo.get_by!(Week, start_date: Date.from_iso8601!(start_date_str))
        default_layout = case Repo.get_by(AppSetting, key: "default_layout") do
          %AppSetting{value: v} when v in ["pinned", "crammed"] -> v
          _ -> nil
        end
        now = DateTime.utc_now() |> DateTime.truncate(:second)
        dow = Date.day_of_week(date)
        {:ok, tags_c} = Repo.insert(%Container{kind: "day_tags"})
        {:ok, inbox_c} = Repo.insert(%Container{kind: "day_inbox"})
        {_, [day]} = Repo.insert_all(Day,
          [%{date: date, day_of_week: dow, week_id: week.id,
             day_tags_container_id: tags_c.id,
             day_inbox_container_id: inbox_c.id,
             layout: default_layout, tags_customized: false,
             inserted_at: now, updated_at: now}],
          returning: true)
        day_tracks = Repo.all(from st in SlotTrack, where: st.scope == "day")
        Enum.each(day_tracks, fn track ->
          Repo.insert!(%Container{kind: "insertion", slot_track_id: track.id, day_id: day.id})
        end)

        default_names = default_tags_for_dow(dow)
        if default_names != [] do
          Repo.insert_all(ContextTag,
            Enum.map(default_names, &%{name: &1, inserted_at: now, updated_at: now}),
            on_conflict: {:replace, [:updated_at]},
            conflict_target: :name)
          tags = Repo.all(from t in ContextTag, where: t.name in ^default_names)
          tag_map = Map.new(tags, &{&1.name, &1})
          Repo.insert_all("day_context_tags",
            Enum.map(default_names, &%{day_id: day.id, context_tag_id: tag_map[&1].id}))
        end

        day
    end
  end

  defp broadcast_and_reply(socket) do
    week = WeekSerializer.load_week(socket.assigns.start_date)
    payload = %{week: WeekSerializer.week_json(week)}
    broadcast!(socket, "week_updated", payload)
    Phoenix.PubSub.broadcast(Sheetwork.PubSub, "worksheets:changed", %{path: socket.assigns.start_date})
    {:reply, {:ok, payload}, socket}
  end

end
