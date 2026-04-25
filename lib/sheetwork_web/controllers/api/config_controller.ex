defmodule SheetworkWeb.Api.ConfigController do
  use SheetworkWeb, :controller

  import Ecto.Query

  alias Sheetwork.Repo
  alias Sheetwork.Schema.{DefaultDayTag, DefaultMeta, SlotTrack, SchedulingTarget, AppSetting, Container, Task}

  # ── Global (non-user-scoped) ─────────────────────────────────────────────────

  def show(conn, _params) do
    rows = Repo.all(from d in DefaultDayTag, order_by: [d.day_of_week, d.tag_name])
    grouped =
      rows
      |> Enum.group_by(& &1.day_of_week, & &1.tag_name)
      |> Map.new(fn {k, v} -> {Integer.to_string(k), v} end)

    json(conn, %{default_day_tags: grouped})
  end

  def show_quote(conn, _params) do
    dm = Repo.one(DefaultMeta) || %DefaultMeta{}
    q = (dm.data || %{})["quote"] || %{}
    json(conn, %{default_quote: %{text: q["text"], author: q["author"]}})
  end

  def update_quote(conn, %{"text" => text} = params) do
    author = Map.get(params, "author")
    Repo.transaction(fn ->
      dm = Repo.one(DefaultMeta)
      new_data = ((dm && dm.data) || %{}) |> Map.put("quote", %{"text" => text, "author" => author})
      if dm do
        dm |> Ecto.Changeset.change(data: new_data) |> Repo.update!()
      else
        Repo.insert!(%DefaultMeta{data: new_data})
      end
    end)
    json(conn, %{ok: true})
  end

  def tags(conn, _params) do
    only = Repo.all(from t in Task, select: t.only_tags) |> List.flatten() |> Enum.reject(&is_nil/1)
    except = Repo.all(from t in Task, select: t.except_tags) |> List.flatten() |> Enum.reject(&is_nil/1)
    names = (only ++ except) |> Enum.uniq() |> Enum.sort()
    json(conn, %{tags: names})
  end

  def update(conn, %{"default_day_tags" => incoming}) do
    rows =
      Enum.flat_map(incoming, fn {dow_str, tags} ->
        dow = String.to_integer(dow_str)
        Enum.map(tags, &%{day_of_week: dow, tag_name: &1})
      end)

    Repo.transaction(fn ->
      Repo.delete_all(DefaultDayTag)
      if rows != [], do: Repo.insert_all(DefaultDayTag, rows)
    end)

    json(conn, %{ok: true})
  end

  # GET /api/default-slot-targets
  def show_default_slot_targets(conn, _params) do
    targets = Repo.all(from st in SchedulingTarget, order_by: st.name)
    data = Map.new(targets, fn st ->
      entry = %{label: st.display_name}
      entry = if st.target, do: Map.put(entry, :target, st.target), else: entry
      {st.name, entry}
    end)
    json(conn, %{default_slot_targets: data})
  end

  # PUT /api/default-slot-targets
  def update_default_slot_targets(conn, %{"default_slot_targets" => data}) when is_map(data) do
    Repo.transaction(fn ->
      Enum.each(data, fn {name, cfg} ->
        updates =
          [display_name: cfg["label"], target: cfg["target"]]
          |> Enum.reject(fn {_, v} -> is_nil(v) end)

        if updates != [] do
          Repo.update_all(from(st in SchedulingTarget, where: st.name == ^name), set: updates)
        end
      end)
    end)
    json(conn, %{ok: true})
  end

  def log_error(conn, %{"message" => message} = params) do
    stack = Map.get(params, "stack", "")
    ts = DateTime.utc_now() |> DateTime.to_time() |> Time.to_string() |> String.slice(0, 12)
    entry = if stack != "", do: "[#{ts}] [fe-error] #{message}\n#{stack}\n", else: "[#{ts}] [fe-error] #{message}\n"
    IO.puts("\e[31m[fe-error] #{message}\e[0m")
    File.write!("tmp/fe_debug.log", entry, [:append])
    json(conn, %{ok: true})
  end

  # ── User-scoped ───────────────────────────────────────────────────────────────

  def slot_tracks(conn, _params) do
    user_id = conn.assigns.current_scope.user.id
    tracks = Repo.all(from st in SlotTrack, where: st.user_id == ^user_id, order_by: st.name)
    json(conn, %{slot_tracks: Enum.map(tracks, fn st ->
      %{id: st.id, name: st.name, display_name: st.display_name, scope: st.scope}
    end)})
  end

  # GET /api/slot-registry
  # Returns all slot_tracks for the current user as {name => {label, scope, offers}}.
  def show_slot_registry(conn, _params) do
    user_id = conn.assigns.current_scope.user.id
    tracks = Repo.all(from st in SlotTrack, where: st.user_id == ^user_id, order_by: st.name)
    registry = Map.new(tracks, fn st ->
      {st.name, %{label: st.display_name, scope: st.scope, offers: st.offers || []}}
    end)
    json(conn, %{slot_registry: registry})
  end

  # PUT /api/slot-registry
  # Accepts {slot_registry: {name => {label, scope, offers}}}.
  def update_slot_registry(conn, %{"slot_registry" => data}) when is_map(data) do
    user_id = conn.assigns.current_scope.user.id

    blank = Enum.filter(data, fn {_, cfg} -> cfg["label"] |> to_string() |> String.trim() == "" end)
    if blank != [] do
      names = blank |> Enum.map(&elem(&1, 0)) |> Enum.join(", ")
      conn |> put_status(422) |> json(%{error: "label required for: #{names}"})
    else
      now = DateTime.utc_now() |> DateTime.truncate(:second)

      track_ids =
        Repo.transaction(fn ->
          Enum.map(data, fn {name, cfg} ->
            existing_id = Repo.one(from st in SlotTrack,
              where: st.name == ^name and st.user_id == ^user_id, select: st.id)

            if is_nil(existing_id) do
              {:ok, track} =
                Repo.insert(%SlotTrack{
                  name: name,
                  display_name: cfg["label"] || name,
                  scope: cfg["scope"] || "day",
                  offers: cfg["offers"] || [],
                  user_id: user_id
                })
              track.id
            else
              updates =
                [display_name: cfg["label"], scope: cfg["scope"], offers: cfg["offers"]]
                |> Enum.reject(fn {_, v} -> is_nil(v) end)
                |> Keyword.put(:updated_at, now)
              Repo.update_all(from(st in SlotTrack, where: st.id == ^existing_id), set: updates)
              existing_id
            end
          end)
        end)

      {:ok, track_ids} = track_ids
      Enum.each(track_ids, &Sheetwork.SlotTracks.ensure_insertion_containers_for_track(user_id, &1))

      Sheetwork.PdfWorker.invalidate_weekly_cache(user_id)
      Phoenix.PubSub.broadcast(Sheetwork.PubSub, "worksheets:changed", %{path: "config"})
      json(conn, %{ok: true})
    end
  end

  # DELETE /api/slot-registry/:name
  def delete_slot_track(conn, %{"name" => name}) do
    user_id = conn.assigns.current_scope.user.id

    case Repo.one(from st in SlotTrack, where: st.name == ^name and st.user_id == ^user_id) do
      nil ->
        conn |> put_status(404) |> json(%{error: "not found"})
      track ->
        Repo.transaction(fn ->
          container_ids = Repo.all(from c in Container, where: c.slot_track_id == ^track.id, select: c.id)
          if container_ids != [] do
            Repo.delete_all(from t in Task, where: t.container_id in ^container_ids)
            Repo.delete_all(from c in Container, where: c.id in ^container_ids)
          end
          Repo.delete_all(from st in SlotTrack, where: st.id == ^track.id)
        end)
        Sheetwork.PdfWorker.invalidate_weekly_cache(user_id)
        Phoenix.PubSub.broadcast(Sheetwork.PubSub, "worksheets:changed", %{path: "config"})
        json(conn, %{ok: true})
    end
  end

  def show_app_settings(conn, _params) do
    user_id = conn.assigns.current_scope.user.id
    settings = Repo.all(from s in AppSetting, where: s.user_id == ^user_id)
    data = Map.new(settings, fn s -> {s.key, s.value} end)
    data = Map.put(data, "env", Mix.env() |> to_string())
    json(conn, %{app_settings: data})
  end

  def update_app_settings(conn, %{"app_settings" => data}) when is_map(data) do
    user_id = conn.assigns.current_scope.user.id

    Repo.transaction(fn ->
      Enum.each(data, fn {key, value} ->
        case Repo.get_by(AppSetting, key: key, user_id: user_id) do
          nil -> Repo.insert!(%AppSetting{key: key, value: to_string(value), user_id: user_id})
          existing -> Repo.update!(AppSetting.changeset(existing, %{value: to_string(value)}))
        end
      end)
    end)
    json(conn, %{ok: true})
  end
end
