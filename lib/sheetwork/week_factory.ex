defmodule Sheetwork.WeekFactory do
  @moduledoc """
  Creates new weeks in the DB from the base template YAML.

  Unlike the Importer (which reads instance YAML files), WeekFactory creates
  weeks programmatically — no instance YAML required. Default day tags are
  loaded from the DB and applied to each day.
  """

  import Ecto.Query

  alias Sheetwork.{Importer, Repo}
  alias Sheetwork.Schema.{DefaultDayTag, DefaultQuote, DefaultSlotTargets, Tag, WeekSlot}

  @doc """
  Create a new week starting on `start_date` (must be a Monday).

  Reads structural config (routines, slots, etc.) from the base template YAML,
  applies default day tags from the DB, and persists everything.
  """
  def create(%Date{} = start_date) do
    if Date.day_of_week(start_date) != 1 do
      {:error, :not_a_monday}
    else
      ws_root = Application.fetch_env!(:sheetwork, :worksheets_path)
      base_path = Path.join([ws_root, "templates", "weekly.yml"])

      with {:ok, week} <- build_week(base_path, ws_root, start_date) do
        Importer.persist_week_struct(week)
      end
    end
  rescue
    e -> {:error, e}
  end

  # ── Private ──────────────────────────────────────────────────────────────────

  defp build_week(base_path, _root_dir, start_date) do
    end_date = Date.add(start_date, 6)

    base_data = YamlElixir.read_from_file!(base_path)

    data = Map.put(base_data, "week_date_range", %{
      "start" => Date.to_iso8601(start_date),
      "end"   => Date.to_iso8601(end_date)
    })

    week = Importer.build_week_struct_from_data(data)

    default_tags = load_default_day_tags()
    all_tag_names = week.days |> Enum.flat_map(fn d -> Enum.map(d.tags, & &1.name) end) |> Enum.uniq()
    extra_tag_names = default_tags |> Map.values() |> List.flatten() |> Enum.uniq()
    new_tag_names = Enum.reject(extra_tag_names, &(&1 in all_tag_names))

    tag_map =
      (week.days |> Enum.flat_map(& &1.tags) |> Enum.uniq_by(& &1.name))
      |> Map.new(& {&1.name, &1})

    extra_tag_map =
      Map.new(new_tag_names, fn name ->
        {name, %Tag{name: name, label: title_case(name)}}
      end)

    tag_map = Map.merge(tag_map, extra_tag_map)

    days =
      Enum.map(week.days, fn day ->
        extra = Map.get(default_tags, day.day_of_week, [])
        existing = MapSet.new(day.tags, & &1.name)
        new_tags = extra |> Enum.reject(&MapSet.member?(existing, &1)) |> Enum.map(&Map.fetch!(tag_map, &1))
        %{day | tags: day.tags ++ new_tags}
      end)

    default_quote = Repo.one(DefaultQuote)
    quote =
      case default_quote do
        %DefaultQuote{text: text} when is_binary(text) and text != "" ->
          %Sheetwork.Schema.Quote{text: text, author: default_quote.author}
        _ -> nil
      end

    default_targets = (Repo.one(DefaultSlotTargets) || %DefaultSlotTargets{data: %{}}).data
    week_slots = build_week_slots_from_db(default_targets)

    {:ok, %{week | days: days, quote: quote, week_slots: week_slots}}
  rescue
    e -> {:error, e}
  end

  defp load_default_day_tags do
    Repo.all(from d in DefaultDayTag, select: {d.day_of_week, d.tag_name})
    |> Enum.group_by(fn {dow, _} -> dow end, fn {_, tag} -> tag end)
  end

  defp build_week_slots_from_db(slot_targets) do
    slot_targets
    |> Enum.filter(fn {_name, cfg} -> Map.get(cfg, "scope") == "week" end)
    |> Enum.with_index(1)
    |> Enum.map(fn {{slot_type, _cfg}, pos} ->
      %WeekSlot{slot_type: slot_type, position: pos, tasks: []}
    end)
  end

  defp title_case(slug) do
    slug |> String.split("-") |> Enum.map(&String.capitalize/1) |> Enum.join(" ")
  end
end
