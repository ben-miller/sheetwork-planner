defmodule Sheetwork.Doc.Builder do
  @moduledoc """
  Builds a `%Sheetwork.Doc{}` from a YAML file or a pre-loaded map.

  Handles:
  - Base file merging (`base:` key in instance YAML)
  - Tag filtering, insert expansion (weekly template)
  - Date generation and formatting (weekly template)
  """

  alias Sheetwork.Doc
  alias Sheetwork.Doc.Tags

  @day_abbrevs ~w[mon tue wed thu fri sat sun]
  @day_names_long ~w[Monday Tuesday Wednesday Thursday Friday Saturday Sunday]
  @day_names_short ~w[Mon Tue Wed Thu Fri Sat Sun]
  @month_names_long ~w[January February March April May June
                       July August September October November December]
  @month_names_short ~w[Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec]

  @doc """
  Load a YAML file, merge with its `base:` file if present, and build a Doc.

  `root_dir` — directory from which `base:` paths are resolved.
  Defaults to the directory containing the YAML file.
  Set this to the project root when `base:` paths are project-relative
  (e.g. `base: templates/weekly.yml` in the worksheets repo).
  """
  def from_yaml_file(path, root_dir: root_dir) do
    effective_root = root_dir || Path.dirname(path)
    data = YamlElixir.read_from_file!(path)

    data =
      case data["base"] do
        nil ->
          data

        base_rel ->
          base_path = Path.join(effective_root, base_rel)
          base_data = YamlElixir.read_from_file!(base_path)
          # Instance values override base values
          Map.merge(base_data, data)
      end

    from_data(data)
  end

  def from_yaml_file(path), do: from_yaml_file(path, root_dir: nil)

  @doc """
  Build a Doc from a pre-loaded (and optionally pre-merged) map.
  """
  def from_data(%{"template" => "basic"} = data) do
    %Doc{template: "basic", data: data}
  end

  def from_data(%{"template" => "weekly"} = data) do
    %Doc{template: "weekly", data: resolve_weekly(data)}
  end

  def from_data(data) do
    %Doc{template: Map.get(data, "template", "basic"), data: data}
  end

  # ── Weekly resolution ────────────────────────────────────────────────────────

  defp resolve_weekly(data) do
    dates = generate_dates(data["week_date_range"])
    day_tags_config = data["day_tags"] || %{}

    all_day_tags = Enum.map(dates, &Tags.compute_day_tags(&1, day_tags_config))

    col_labels = Enum.map(dates, &format_weekday_long/1)

    days =
      [dates, all_day_tags]
      |> Enum.zip()
      |> Enum.map(fn {date, tags} ->
        inserts = Tags.compute_day_inserts(date, day_tags_config)

        checklist_section =
          data["daily_checklist_section"]
          |> expand_and_filter_section(inserts, tags)

        reflection_items =
          data
          |> Map.get("reflection_items", [])
          |> Tags.filter_items(tags)

        {task_names, tag_list} =
          day_tags_config
          |> Map.get(abbrev_for(date))
          |> extract_day_summary()

        %{
          "date_long" => format_date_long(date),
          "date_short" => format_date_short(date),
          "task_names" => task_names,
          "tag_list" => tag_list,
          "checklist_section" => checklist_section,
          "reflection_items" => reflection_items
        }
      end)

    data
    |> Map.put("week_header", week_header(dates))
    |> Map.put("col_labels", col_labels)
    |> Map.put("all_day_tags", all_day_tags)
    |> Map.put("dates", Enum.map(dates, &Date.to_iso8601/1))
    |> Map.put("days", days)
  end

  defp expand_and_filter_section(section, inserts, tags) do
    section
    |> Map.update("items", [], &Tags.expand_inserts(&1, inserts))
    |> Tags.filter_section(tags)
  end

  # ── Date utilities ───────────────────────────────────────────────────────────

  defp generate_dates(%{"start" => start_val, "end" => end_val}) do
    start_date = parse_date(start_val)
    end_date = parse_date(end_val)
    Date.range(start_date, end_date) |> Enum.to_list()
  end

  defp parse_date(%Date{} = d), do: d
  defp parse_date(val) when is_binary(val), do: Date.from_iso8601!(val)
  defp parse_date(val), do: Date.from_iso8601!(to_string(val))

  defp abbrev_for(%Date{} = date) do
    Enum.at(@day_abbrevs, Date.day_of_week(date) - 1)
  end

  defp format_weekday_long(%Date{} = date) do
    Enum.at(@day_names_long, Date.day_of_week(date) - 1)
  end

  defp format_date_long(%Date{} = date) do
    dow = Enum.at(@day_names_long, Date.day_of_week(date) - 1)
    month = Enum.at(@month_names_long, date.month - 1)
    "#{dow}, #{month} #{date.day}#{ordinal_suffix(date.day)}, #{date.year}"
  end

  defp format_date_short(%Date{} = date) do
    dow = Enum.at(@day_names_short, Date.day_of_week(date) - 1)
    month = Enum.at(@month_names_short, date.month - 1)
    "#{dow}, #{month} #{date.day}"
  end

  defp week_header([start_date | _] = dates) do
    end_date = List.last(dates)
    "Week of " <> format_date_range(start_date, end_date)
  end

  defp format_date_range(start_date, end_date) do
    start_month = Enum.at(@month_names_long, start_date.month - 1)
    end_month = Enum.at(@month_names_long, end_date.month - 1)
    year = start_date.year

    if start_date.month == end_date.month do
      "#{start_month} #{start_date.day}-#{end_date.day}, #{year}"
    else
      "#{start_month} #{start_date.day} to #{end_month} #{end_date.day}, #{year}"
    end
  end

  defp ordinal_suffix(n) when n in [1, 21, 31], do: "st"
  defp ordinal_suffix(n) when n in [2, 22], do: "nd"
  defp ordinal_suffix(n) when n in [3, 23], do: "rd"
  defp ordinal_suffix(_), do: "th"

  # ── Day summary extraction ───────────────────────────────────────────────────

  defp extract_day_summary(nil), do: {[], []}
  defp extract_day_summary(entry) when is_list(entry), do: {[], entry}

  defp extract_day_summary(entry) when is_map(entry) do
    tag_list = entry |> Map.get("tags", []) |> List.wrap()

    task_names =
      entry
      |> Enum.reject(fn {k, _} -> k == "tags" end)
      |> Enum.flat_map(fn {_key, val} ->
        items =
          case val do
            list when is_list(list) -> list
            %{"items" => items} -> items
            other -> [other]
          end

        Enum.flat_map(items, fn
          %{"text" => text} -> [text]
          text when is_binary(text) -> [text]
          _ -> []
        end)
      end)

    {task_names, tag_list}
  end
end
