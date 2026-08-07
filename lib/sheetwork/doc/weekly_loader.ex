defmodule Sheetwork.Doc.WeeklyLoader do
  @moduledoc """
  Builds a `%Sheetwork.Doc{}` from a DB-backed `%Sheetwork.Schema.Week{}` —
  the persisted-scheduling-data render path, as opposed to the DB-free YAML
  path in `Sheetwork.Doc.Builder`.

  Everything here is free to touch `Repo`; the actual Typst-format assembly
  is delegated back to `Sheetwork.Doc.Builder.build_week_doc/2`, which is
  pure and shared between both paths.

  ## Render path

      DB ──► Repo.preload(Week, deep) ──► from_week ──► %Doc{} ──► Pdf.render
  """

  alias Sheetwork.Doc
  alias Sheetwork.Doc.Builder
  alias Sheetwork.Repo
  alias Sheetwork.{Scheduling, TemplateRoutines}
  alias Sheetwork.Schema.{Week, Day, Container, ContextTag, SlotTrack, DefaultDayTag, AppSetting}

  @doc """
  Build a Doc from a `%Week{}` struct or an integer week id.

  When passed a `%Week{}`, associations must already be preloaded.
  When passed an integer id, loads and preloads from the DB automatically.
  """
  def from_week(%Week{} = week) do
    resolved = resolve_week(week)
    %Doc{template: "weekly", data: Builder.build_week_doc(resolved, week)}
  end

  def from_week(week_id) when is_integer(week_id) do
    week =
      Repo.get!(Week, week_id)
      |> Repo.preload([
        week_slot_containers: [:slot_track, tasks: :children],
        days: [
          :context_tags,
          day_tags_container: [tasks: :children],
          insertion_containers: [:slot_track, tasks: :children]
        ]
      ])

    from_week(week)
  end

  @doc """
  Build a Doc containing only the day pages for dates in [start_date, end_date].
  No title page is rendered (show_title_page: false).
  Loads all weeks that overlap the range from the DB, scoped to user_id.
  """
  def from_date_range(%Date{} = start_date, %Date{} = end_date, user_id) do
    import Ecto.Query

    range_query = from w in Week,
      where: w.start_date <= ^end_date and w.end_date >= ^start_date and w.user_id == ^user_id

    weeks =
      Repo.all(range_query)
      |> Repo.preload([
        week_slot_containers: [:slot_track, tasks: :children],
        days: [
          :context_tags,
          day_tags_container: [tasks: :children],
          insertion_containers: [:slot_track, tasks: :children]
        ]
      ])

    days =
      weeks
      |> Enum.flat_map(fn week ->
        resolved = resolve_week(week)
        Enum.filter(resolved.days, fn rd ->
          Date.compare(rd.day.date, start_date) != :lt and
            Date.compare(rd.day.date, end_date) != :gt
        end)
      end)
      |> Enum.sort_by(& &1.day.date)
      |> Enum.map(&Builder.build_day_map/1)

    %Doc{template: "weekly", data: %{
      "template" => "weekly",
      "show_title_page" => false,
      "week_header" => "",
      "col_labels" => [],
      "all_day_tags" => [],
      "core_habits" => [],
      "days" => days
    }}
  end

  @doc """
  Normalize a preloaded `%Week{}` and resolve it into a `%ResolvedWeek{}`.

  Convenience entry point for IEx exploration and any caller that has a loaded
  Week struct and wants the fully-resolved scheduling output in one call:

      week = SheetworkWeb.WeekSerializer.load_week("2026-03-09")
      rw = Sheetwork.Doc.WeeklyLoader.resolve_week(week)
      rw.days |> hd() |> IO.inspect(pretty: true, limit: :infinity)
  """
  def resolve_week(%Week{} = week) do
    # Only hit the DB for template routines when this is a persisted week.
    # In-memory weeks (from Builder.from_data) have id: nil and
    # carry YAML-parsed routines already; no DB query needed.
    if week.id do
      week |> fill_virtual_days() |> normalize_week_with_dates() |> Scheduling.resolve_week()
    else
      Builder.resolve_in_memory(week)
    end
  end

  @doc "Fill in virtual (non-persisted) Day structs for any dates in the week that don't have a DB row."
  def fill_virtual_days(week) do
    import Ecto.Query
    existing_dates = MapSet.new(week.days, & &1.date)
    missing_dates = Date.range(week.start_date, week.end_date)
      |> Enum.reject(&MapSet.member?(existing_dates, &1))

    if missing_dates == [] do
      week
    else
      user_id = week.user_id
      default_day_tags = Repo.all(DefaultDayTag) |> Enum.group_by(& &1.day_of_week, & &1.tag_name)
      default_layout = case Repo.one(from s in AppSetting, where: s.key == "default_layout" and s.user_id == ^user_id) do
        %AppSetting{value: v} when v in ["pinned", "crammed"] -> v
        _ -> nil
      end
      all_tag_names = Map.values(default_day_tags) |> List.flatten() |> Enum.uniq()
      tag_registry = Repo.all(from t in ContextTag, where: t.name in ^all_tag_names) |> Map.new(&{&1.name, &1})
      day_tracks = Repo.all(from st in SlotTrack, where: st.scope == "day" and st.user_id == ^user_id)

      virtual_days = Enum.map(missing_dates, fn date ->
        dow = Date.day_of_week(date)
        context_tags = Map.get(default_day_tags, dow, [])
          |> Enum.filter(&Map.has_key?(tag_registry, &1))
          |> Enum.map(&tag_registry[&1])
        insertion_containers = Enum.map(day_tracks, fn track ->
          %Container{id: nil, kind: "insertion", slot_track_id: track.id, slot_track: track, day_id: nil, tasks: []}
        end)
        %Day{
          id: nil, date: date, day_of_week: dow, layout: default_layout,
          exclude_agenda: false, tags_customized: false,
          context_tags: context_tags,
          day_tags_container: %Container{id: nil, kind: "day_tags", tasks: []},
          day_inbox_container: %Container{id: nil, kind: "day_inbox", tasks: []},
          insertion_containers: insertion_containers
        }
      end)

      all_days = (week.days ++ virtual_days) |> Enum.sort_by(& &1.date)
      %{week | days: all_days}
    end
  end

  defp normalize_week_with_dates(week) do
    user_id = week.user_id
    {days, _cache} = Enum.map_reduce(week.days, %{}, fn day, cache ->
      {template, new_cache} = cached_load_for_date(user_id, day.date, cache)
      insertion_containers = Enum.map(day.insertion_containers, &Builder.with_root_tasks/1)
      normalized = %{day | schedule: %{routines: template}, insertion_containers: insertion_containers}
      {normalized, new_cache}
    end)

    week_slot_containers = (week.week_slot_containers || []) |> Enum.map(&Builder.with_root_tasks/1)

    %{week | days: days, week_slot_containers: week_slot_containers}
  end

  defp cached_load_for_date(user_id, date, cache) do
    case Map.fetch(cache, date) do
      {:ok, routines} -> {routines, cache}
      :error ->
        routines = TemplateRoutines.load_for_date(user_id, date)
        {routines, Map.put(cache, date, routines)}
    end
  end
end
