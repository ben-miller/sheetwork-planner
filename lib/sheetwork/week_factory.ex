defmodule Sheetwork.WeekFactory do
  @moduledoc """
  Creates new weeks in the DB without reading any YAML files.

  Default day tags are loaded from the DB and applied to each day.
  Reflection prompts are hardcoded. Slot containers (insertion + week_slot)
  are created for all currently configured SlotTrack rows.
  """

  import Ecto.Query

  alias Sheetwork.Repo
  alias Sheetwork.Schema.{
    Week, Day, Container, Tag, Quote, ReflectionPrompt,
    SlotTrack, DefaultDayTag, DefaultQuote
  }

  @reflection_prompts [
    "What did you dream of last night?",
    "What did you accomplish? What did you avoid doing?",
    "What did you enjoy doing? Who did you enjoy doing it with?",
    "What's on your mind?"
  ]

  @day_abbrevs ~w[mon tue wed thu fri sat sun]

  @doc """
  Create a new week starting on `start_date` (must be a Monday).
  Idempotent: calling again for an existing week re-creates reflection prompts
  and quote, but leaves days and their tags untouched.
  """
  def create(%Date{} = start_date) do
    if Date.day_of_week(start_date) != 1 do
      {:error, :not_a_monday}
    else
      do_create(start_date)
    end
  rescue
    e -> {:error, e}
  end

  # ── Private ──────────────────────────────────────────────────────────────────

  defp do_create(start_date) do
    end_date = Date.add(start_date, 6)
    dates = Date.range(start_date, end_date) |> Enum.to_list()

    default_tags = load_default_day_tags()
    all_tag_names =
      (Enum.flat_map(dates, fn date ->
        dow = Date.day_of_week(date)
        abbrev = Enum.at(@day_abbrevs, dow - 1)
        [abbrev, if(dow >= 6, do: "weekend", else: "weekday")]
       end) ++ (Map.values(default_tags) |> List.flatten()))
      |> Enum.uniq()

    default_quote = Repo.one(DefaultQuote)

    lock_key = :erlang.phash2(Date.to_iso8601(start_date))

    result =
      Ecto.Multi.new()
      |> Ecto.Multi.run(:lock, fn repo, _changes ->
        Ecto.Adapters.SQL.query!(repo, "SELECT pg_advisory_xact_lock($1)", [lock_key])
        {:ok, :locked}
      end)
      |> Ecto.Multi.run(:tags, fn _repo, _changes ->
        upsert_tags(all_tag_names)
      end)
      |> Ecto.Multi.run(:week, fn _repo, _changes ->
        now = DateTime.utc_now() |> DateTime.truncate(:second)
        attrs = %{start_date: start_date, end_date: end_date, config: %{},
                  inserted_at: now, updated_at: now}
        {_, [saved]} = Repo.insert_all(Week, [attrs],
          on_conflict: {:replace, [:end_date, :config, :updated_at]},
          conflict_target: [:start_date],
          returning: true)
        {:ok, saved}
      end)
      |> Ecto.Multi.run(:clear_week_data, fn _repo, %{week: saved_week} ->
        Repo.delete_all(from q in Quote, where: q.week_id == ^saved_week.id)
        Repo.delete_all(from rp in ReflectionPrompt, where: rp.week_id == ^saved_week.id)
        {:ok, :ok}
      end)
      |> Ecto.Multi.run(:quote, fn _repo, %{week: saved_week} ->
        case default_quote do
          %DefaultQuote{text: text} when is_binary(text) and text != "" ->
            Repo.insert(%Quote{week_id: saved_week.id, text: text, author: default_quote.author})
          _ ->
            {:ok, nil}
        end
      end)
      |> Ecto.Multi.run(:reflection_prompts, fn _repo, %{week: saved_week} ->
        prompts = @reflection_prompts
          |> Enum.with_index(1)
          |> Enum.map(fn {text, pos} ->
            {:ok, p} = Repo.insert(%ReflectionPrompt{
              position: pos, text: text, only_tags: [], except_tags: [], week_id: saved_week.id
            })
            p
          end)
        {:ok, prompts}
      end)
      |> Ecto.Multi.run(:days, fn _repo, %{week: saved_week, tags: tag_map} ->
        days = Enum.map(dates, fn date ->
          persist_day(date, saved_week.id, tag_map, default_tags)
        end)
        {:ok, days}
      end)
      |> Ecto.Multi.run(:week_slot_containers, fn _repo, %{week: saved_week} ->
        containers = persist_week_slot_containers(saved_week.id)
        {:ok, containers}
      end)
      |> Repo.transaction()

    case result do
      {:ok, %{week: saved_week, quote: saved_quote, reflection_prompts: prompts, days: days}} ->
        {:ok, %{saved_week | quote: saved_quote, reflection_prompts: prompts, days: days,
                              week_slot_containers: []}}
      {:error, _step, reason, _changes} ->
        {:error, reason}
    end
  end

  defp persist_day(date, week_id, tag_map, default_tags) do
    dow = Date.day_of_week(date)
    abbrev = Enum.at(@day_abbrevs, dow - 1)
    is_weekend = dow >= 6
    auto_tags = [abbrev, if(is_weekend, do: "weekend", else: "weekday")]
    extra_tags = Map.get(default_tags, dow, [])
    all_day_tag_names = (auto_tags ++ extra_tags) |> Enum.uniq()

    now = DateTime.utc_now() |> DateTime.truncate(:second)
    existing_day = Repo.get_by(Day, date: date)

    saved_day =
      if is_nil(existing_day) do
        {:ok, day_tags_container} = Repo.insert(%Container{kind: "day_tags"})

        {_, [inserted]} =
          Repo.insert_all(Day,
            [%{date: date, day_of_week: dow, week_id: week_id,
               day_tags_container_id: day_tags_container.id,
               inserted_at: now, updated_at: now}],
            returning: true)

        day_tag_rows = Enum.map(all_day_tag_names, fn name ->
          %{day_id: inserted.id, tag_id: tag_map[name].id}
        end)
        if day_tag_rows != [], do: Repo.insert_all("day_tags", day_tag_rows)

        inserted
      else
        {:ok, updated} =
          Repo.update(Ecto.Changeset.change(existing_day,
            week_id: week_id, day_of_week: dow, updated_at: now))
        updated
      end

    day_tracks = Repo.all(from st in SlotTrack, where: st.scope == "day")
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

  defp persist_week_slot_containers(week_id) do
    week_tracks = Repo.all(from st in SlotTrack, where: st.scope == "week", order_by: st.name)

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

  defp upsert_tags(names) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    rows = Enum.map(names, fn name ->
      %{name: name, label: title_case(name), inserted_at: now, updated_at: now}
    end)

    Repo.insert_all(Tag, rows,
      on_conflict: {:replace, [:label, :updated_at]},
      conflict_target: :name)

    tags = Repo.all(from t in Tag, where: t.name in ^names)
    {:ok, Map.new(tags, &{&1.name, &1})}
  end

  defp load_default_day_tags do
    Repo.all(from d in DefaultDayTag, select: {d.day_of_week, d.tag_name})
    |> Enum.group_by(fn {dow, _} -> dow end, fn {_, tag} -> tag end)
  end

  defp title_case(slug) do
    slug |> String.split("-") |> Enum.map(&String.capitalize/1) |> Enum.join(" ")
  end
end
