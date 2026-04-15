defmodule Sheetwork.WeekFactory do
  @moduledoc """
  Creates new weeks in the DB for a specific user without reading any YAML files.

  Default day tags are loaded from the DB and applied to each day.
  Slot containers (insertion + week_slot) are created for all currently
  configured SlotTrack rows belonging to the user.
  """

  import Ecto.Query

  alias Sheetwork.Repo
  alias Sheetwork.Schema.{
    Week, Day, Container,
    SlotTrack, DefaultDayTag, DefaultMeta, ContextTag, AppSetting
  }

  @doc """
  Build a virtual `%Week{}` for `user_id` and `start_date` without touching the DB.

  All days have `id: nil` and empty insertion containers (nil `container_id`).
  Context tags are populated from `DefaultDayTag` so the template renders
  correctly. Used by `WeekController` for future weeks.
  """
  def virtual_week(user_id, %Date{} = start_date) do
    end_date = Date.add(start_date, 6)
    dates = Date.range(start_date, end_date) |> Enum.to_list()

    default_day_tags = load_default_day_tags()
    default_layout = load_default_layout(user_id)

    all_tag_names = Map.values(default_day_tags) |> List.flatten() |> Enum.uniq()
    tag_rows = Repo.all(from r in ContextTag, where: r.name in ^all_tag_names)
    registry_map = Map.new(tag_rows, &{&1.name, &1})

    day_tracks = Repo.all(from st in SlotTrack, where: st.scope == "day" and st.user_id == ^user_id)

    default_meta = Repo.one(DefaultMeta)
    default_meta_data = (default_meta && default_meta.data) || %{}

    days = Enum.map(dates, fn date ->
      dow = Date.day_of_week(date)
      default_names = Map.get(default_day_tags, dow, [])
      context_tags = default_names
        |> Enum.filter(&Map.has_key?(registry_map, &1))
        |> Enum.map(&registry_map[&1])

      insertion_containers = Enum.map(day_tracks, fn track ->
        %Container{id: nil, kind: "insertion", slot_track_id: track.id, slot_track: track, day_id: nil, tasks: []}
      end)

      %Day{
        id: nil,
        date: date,
        day_of_week: dow,
        layout: default_layout,
        exclude_agenda: false,
        tags_customized: false,
        context_tags: context_tags,
        day_tags_container: %Container{id: nil, kind: "day_tags", tasks: []},
        day_inbox_container: %Container{id: nil, kind: "day_inbox", tasks: []},
        insertion_containers: insertion_containers
      }
    end)

    %Week{
      id: nil,
      user_id: user_id,
      start_date: start_date,
      end_date: end_date,
      config: %{},
      meta: default_meta_data,
      week_slot_containers: [],
      days: days
    }
  end

  @doc """
  Create a new week starting on `start_date` (must be a Monday) for `user_id`.
  Idempotent: calling again for an existing week re-creates the week record
  but leaves days and their tags untouched.
  """
  def create(user_id, %Date{} = start_date) do
    if Date.day_of_week(start_date) != 1 do
      {:error, :not_a_monday}
    else
      do_create(user_id, start_date)
    end
  rescue
    e -> {:error, e}
  end

  # ── Private ──────────────────────────────────────────────────────────────────

  defp do_create(user_id, start_date) do
    end_date = Date.add(start_date, 6)
    dates = Date.range(start_date, end_date) |> Enum.to_list()

    default_day_tags = load_default_day_tags()
    default_layout = load_default_layout(user_id)

    default_meta = Repo.one(DefaultMeta)
    default_meta_data = (default_meta && default_meta.data) || %{}

    lock_key = :erlang.phash2("#{user_id}-#{Date.to_iso8601(start_date)}")

    result =
      Ecto.Multi.new()
      |> Ecto.Multi.run(:lock, fn repo, _changes ->
        Ecto.Adapters.SQL.query!(repo, "SELECT pg_advisory_xact_lock($1)", [lock_key])
        {:ok, :locked}
      end)
      |> Ecto.Multi.run(:day_registry, fn _repo, _changes ->
        all_names = Map.values(default_day_tags) |> List.flatten() |> Enum.uniq()
        rows = Repo.all(from r in ContextTag, where: r.name in ^all_names)
        {:ok, Map.new(rows, &{&1.name, &1})}
      end)
      |> Ecto.Multi.run(:week, fn _repo, _changes ->
        now = DateTime.utc_now() |> DateTime.truncate(:second)
        attrs = %{user_id: user_id, start_date: start_date, end_date: end_date, config: %{}, meta: default_meta_data,
                  inserted_at: now, updated_at: now}
        {_, [saved]} = Repo.insert_all(Week, [attrs],
          on_conflict: {:replace, [:end_date, :config, :updated_at]},
          conflict_target: [:user_id, :start_date],
          returning: true)
        {:ok, saved}
      end)
      |> Ecto.Multi.run(:days, fn _repo, %{week: saved_week, day_registry: registry_map} ->
        days = Enum.map(dates, fn date ->
          persist_day(user_id, date, saved_week.id, registry_map, default_day_tags, default_layout)
        end)
        {:ok, days}
      end)
      |> Ecto.Multi.run(:week_slot_containers, fn _repo, %{week: saved_week} ->
        containers = persist_week_slot_containers(user_id, saved_week.id)
        {:ok, containers}
      end)
      |> Repo.transaction()

    case result do
      {:ok, %{week: saved_week, days: days}} ->
        {:ok, %{saved_week | days: days, week_slot_containers: []}}
      {:error, _step, reason, _changes} ->
        {:error, reason}
    end
  end

  defp persist_day(user_id, date, week_id, registry_map, default_day_tags, default_layout) do
    dow = Date.day_of_week(date)
    default_names = Map.get(default_day_tags, dow, [])

    now = DateTime.utc_now() |> DateTime.truncate(:second)
    existing_day = Repo.get_by(Day, date: date, week_id: week_id)

    saved_day =
      if is_nil(existing_day) do
        {:ok, day_tags_container} = Repo.insert(%Container{kind: "day_tags"})
        {:ok, day_inbox_container} = Repo.insert(%Container{kind: "day_inbox"})

        {_, [inserted]} =
          Repo.insert_all(Day,
            [%{date: date, day_of_week: dow, week_id: week_id,
               day_tags_container_id: day_tags_container.id,
               day_inbox_container_id: day_inbox_container.id,
               layout: default_layout,
               tags_customized: false,
               inserted_at: now, updated_at: now}],
            returning: true)

        day_tag_rows = default_names
          |> Enum.filter(&Map.has_key?(registry_map, &1))
          |> Enum.map(&%{day_id: inserted.id, context_tag_id: registry_map[&1].id})
        if day_tag_rows != [], do: Repo.insert_all("day_context_tags", day_tag_rows)

        inserted
      else
        changes = %{week_id: week_id, day_of_week: dow, updated_at: now}
        changes = if is_nil(existing_day.day_inbox_container_id) do
          {:ok, c} = Repo.insert(%Container{kind: "day_inbox"})
          Map.put(changes, :day_inbox_container_id, c.id)
        else
          changes
        end
        {:ok, updated} = Repo.update(Ecto.Changeset.change(existing_day, changes))
        updated
      end

    day_tracks = Repo.all(from st in SlotTrack, where: st.scope == "day" and st.user_id == ^user_id)
    Enum.each(day_tracks, fn track ->
      persist_insertion_container(track.id, saved_day.id)
    end)

    saved_day
  end

  defp persist_insertion_container(slot_track_id, day_id) do
    case Repo.one(from c in Container,
           where: c.kind == "insertion" and c.slot_track_id == ^slot_track_id and c.day_id == ^day_id) do
      %Container{} = existing -> existing
      nil ->
        {:ok, container} = Repo.insert(%Container{
          kind: "insertion", slot_track_id: slot_track_id, day_id: day_id
        })
        container
    end
  end

  defp persist_week_slot_containers(user_id, week_id) do
    week_tracks = Repo.all(from st in SlotTrack, where: st.scope == "week" and st.user_id == ^user_id, order_by: st.name)

    Enum.with_index(week_tracks, 1) |> Enum.map(fn {track, pos} ->
      case Repo.one(from c in Container,
             where: c.kind == "week_slot" and c.slot_track_id == ^track.id and c.week_id == ^week_id) do
        %Container{} = existing -> existing
        nil ->
          {:ok, container} = Repo.insert(%Container{
            kind: "week_slot", slot_track_id: track.id, week_id: week_id, position: pos
          })
          container
      end
    end)
  end

  defp load_default_day_tags do
    Repo.all(from d in DefaultDayTag, select: {d.day_of_week, d.tag_name})
    |> Enum.group_by(fn {dow, _} -> dow end, fn {_, tag} -> tag end)
  end

  defp load_default_layout(user_id) do
    case Repo.get_by(AppSetting, key: "default_layout", user_id: user_id) do
      %AppSetting{value: v} when v in ["pinned", "crammed"] -> v
      _ -> nil
    end
  end
end
