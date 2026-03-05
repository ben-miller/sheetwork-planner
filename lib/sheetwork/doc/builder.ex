defmodule Sheetwork.Doc.Builder do
  @moduledoc """
  Builds a `%Sheetwork.Doc{}` from a YAML file, a pre-loaded map, or a
  `%Sheetwork.Schema.Week{}` struct.

  The `%Week{}` struct is the canonical in-memory representation for both
  YAML and DB-loaded data. All business logic (tag filtering, insert expansion,
  date formatting) lives in `from_week/1`.

  ## Two render paths, one resolution function

      YAML ──► Importer.parse_weekly ──► %Week{} ─┐
                                                   ├──► from_week ──► %Doc{} ──► Pdf.render
      DB ──── Repo.preload(Week, deep) ────────────┘
  """

  alias Sheetwork.Doc
  alias Sheetwork.Repo
  alias Sheetwork.Schema.{Week, ChecklistItem, Quote}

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
  def from_yaml_file(path, opts \\ []) do
    root_dir = Keyword.get(opts, :root_dir, Path.dirname(path))

    data =
      YamlElixir.read_from_file!(path)
      |> merge_base(root_dir)

    from_data(data)
  end

  @doc """
  Build a Doc from a pre-loaded (and optionally pre-merged) map.

  For basic templates, wraps the data directly. For weekly templates,
  routes through `Importer.parse_weekly_map/1` and `from_week/1` so all
  resolution logic lives in one place.
  """
  def from_data(%{"template" => "basic"} = data) do
    %Doc{template: "basic", data: data}
  end

  def from_data(%{"template" => "weekly"} = data) do
    {:ok, week} = Sheetwork.Importer.parse_weekly_map(data)
    from_week(week)
  end

  def from_data(data) do
    %Doc{template: Map.get(data, "template", "basic"), data: data}
  end

  defp merge_base(data, root_dir) do
    case data["base"] do
      nil ->
        data

      base_rel ->
        base_path = Path.join(root_dir, base_rel)
        base_data = YamlElixir.read_from_file!(base_path)
        Map.merge(base_data, data)
    end
  end

  @doc """
  Build a Doc from a `%Week{}` struct (in-memory or DB-loaded).

  Accepts either a `%Week{}` with preloaded associations, or an integer
  week id (will load from DB with full preloads).

  This is the single canonical resolution function: tag filtering, insert
  expansion, and date formatting all live here.
  """
  def from_week(%Week{} = week) do
    week = ensure_preloaded(week)
    %Doc{template: "weekly", data: resolve_from_week(week)}
  end

  def from_week(week_id) when is_integer(week_id) do
    week =
      Repo.get!(Week, week_id)
      |> Repo.preload([
        :quote,
        week_slots: :items,
        reflection_prompts: [:only_tags, :except_tags],
        days: [
          :tags,
          insertions: [insertion_items: :children],
          schedule: [
            routines: [
              :only_tags,
              :except_tags,
              sections: [
                checklist_items: [
                  :only_tags,
                  :except_tags,
                  children: [:only_tags, :except_tags]
                ],
                hints: [:only_tags, :except_tags]
              ]
            ]
          ]
        ]
      ])

    from_week(week)
  end

  # ── Week resolution ───────────────────────────────────────────────────────────

  defp resolve_from_week(%Week{} = week) do
    dates = Enum.map(week.days, & &1.date)

    col_labels = Enum.map(dates, &format_weekday_long/1)
    all_day_tags = Enum.map(week.days, fn day -> Enum.map(day.tags, & &1.name) end)

    reflection_prompts = week.reflection_prompts || []
    days = Enum.map(week.days, &resolve_day(&1, reflection_prompts))

    # core_habits is a top-level raw array — Typst's cmp_checklist_grid does its
    # own per-column filtering using matches_tags, so items must keep their
    # only/except as string arrays, not be pre-filtered.
    core_habits = extract_core_habits(week.days)

    base = week.config || %{}

    week_slots = resolve_week_slots(week)

    result =
      base
      |> Map.put("template", "weekly")
      |> Map.put("week_header", week_header(dates))
      |> Map.put("col_labels", col_labels)
      |> Map.put("all_day_tags", all_day_tags)
      |> Map.put("dates", Enum.map(dates, &Date.to_iso8601/1))
      |> Map.put("days", days)
      |> Map.put("core_habits", core_habits)
      |> maybe_put_quote(week)

    if week_slots != [], do: Map.put(result, "week_slots", week_slots), else: result
  end

  # Core habits are the same for every day (same template items, same tags),
  # so we extract them from the first day and convert back to raw map format
  # (string only/except arrays) so the Typst grid renderer can filter per-column.
  defp extract_core_habits([]), do: []

  defp extract_core_habits([first_day | _]) do
    routine = Enum.find(first_day.schedule.routines, &(&1.name == "Core Habits"))

    case routine && Enum.find(routine.sections, &(&1.name == "Core Habits")) do
      nil -> []
      section -> Enum.map(section.checklist_items, &item_to_raw_map/1)
    end
  end

  defp item_to_raw_map(%ChecklistItem{type: :item, text: text, important: important, only_tags: only, except_tags: except}) do
    only_names = Enum.map(only, & &1.name)
    except_names = Enum.map(except, & &1.name)

    if only_names == [] and except_names == [] and not important do
      text
    else
      item = %{"text" => text}
      item = if important, do: Map.put(item, "important", true), else: item
      item = if only_names != [], do: Map.put(item, "only", only_names), else: item
      item = if except_names != [], do: Map.put(item, "except", except_names), else: item
      item
    end
  end

  defp item_to_raw_map(%ChecklistItem{type: :separator, text: nil}), do: "---"
  defp item_to_raw_map(%ChecklistItem{type: :separator, text: text}), do: "--- #{text} ---"
  defp item_to_raw_map(%ChecklistItem{text: text}), do: text

  defp resolve_week_slots(%Week{week_slots: week_slots})
       when is_list(week_slots) and week_slots != [] do
    week_slots
    |> Enum.sort_by(& &1.position)
    |> Enum.map(fn slot ->
      items =
        slot.items
        |> Enum.sort_by(& &1.position)
        |> Enum.map(fn item ->
          base = %{"text" => item.text}
          base = if item.short_name, do: Map.put(base, "short", item.short_name), else: base
          base = if item.tags != [], do: Map.put(base, "tags", item.tags), else: base
          base
        end)

      %{"slot_type" => slot.slot_type, "items" => items}
    end)
  end

  defp resolve_week_slots(_), do: []

  defp maybe_put_quote(data, %Week{quote: nil}), do: data
  defp maybe_put_quote(data, %Week{quote: %Ecto.Association.NotLoaded{}}), do: data

  defp maybe_put_quote(data, %Week{quote: %Quote{text: text, author: author}}) do
    Map.put(data, "quote", %{"text" => text, "author" => author})
  end

  defp resolve_day(day, reflection_prompts) do
    day_tag_names = MapSet.new(day.tags, & &1.name)

    daily_routines =
      day.schedule.routines
      |> Enum.reject(&(&1.name == "Core Habits"))
      |> Enum.filter(&matches_tag_structs?(&1, day_tag_names))

    filtered_items =
      Enum.flat_map(daily_routines, fn routine ->
        case routine.kind do
          :hint_block ->
            hints =
              routine.sections
              |> Enum.flat_map(& &1.hints)
              |> Enum.filter(&matches_tag_structs?(&1, day_tag_names))
              |> Enum.map(& &1.text)

            if hints == [] do
              []
            else
              hint_map = %{"hint_block" => routine.name, "hints" => hints}
              hint_map = if routine.separator,
                do: Map.put(hint_map, "separator", routine.separator), else: hint_map
              [hint_map]
            end

          _ ->
            items =
              Enum.flat_map(routine.sections, fn section ->
                case section.type do
                  :checklist -> filter_and_expand_items(section.checklist_items, day, day_tag_names)
                  :hint -> []
                end
              end)

            if routine.name && items != [], do: ["--- #{routine.name} ---" | items], else: items
        end
      end)

    checklist_section = %{
      "layout" => "flow",
      "num_cols" => 3,
      "items" => filtered_items
    }

    reflection_items =
      reflection_prompts
      |> Enum.filter(&matches_tag_structs?(&1, day_tag_names))
      |> Enum.map(& &1.text)

    day_items =
      daily_routines
      |> Enum.flat_map(fn routine ->
        Enum.flat_map(routine.sections, fn
          %{type: :checklist} = section ->
            section.checklist_items
            |> Enum.filter(&matches_tag_structs?(&1, day_tag_names))
            |> Enum.flat_map(&collect_day_item(&1, day))

          _ -> []
        end)
      end)

    tag_list = Enum.map(day.tags, & &1.name)

    day_map = %{
      "date_long" => format_date_long(day.date),
      "date_short" => format_date_short(day.date),
      "tag_list" => tag_list,
      "checklist_section" => checklist_section,
      "reflection_items" => reflection_items
    }

    if day_items != [], do: Map.put(day_map, "day_items", day_items), else: day_map
  end

  # ── Day items (agenda line) ───────────────────────────────────────────────────

  # Walks template items in routine order, collecting:
  #   :insert markers → all insertion slot items (bold if appointment/core_task/highlight)
  #   :item           → only if appointment, core_task, or highlight (always bold)
  defp collect_day_item(%ChecklistItem{type: :insert} = item, day) do
    insertion = Enum.find(day.insertions, &(&1.name == item.slot_name))

    case insertion do
      nil -> []
      ins ->
        Enum.map(ins.insertion_items, fn nli ->
          if nli.appointment or nli.core_task or nli.highlight do
            %{"text" => nli.text, "bold" => true}
          else
            %{"text" => nli.text}
          end
        end)
    end
  end

  defp collect_day_item(%ChecklistItem{type: type} = item, day)
       when type in [:item, :sub_checklist] do
    if (item.appointment or item.core_task or item.highlight) and
         matches_only_insert?(item, day.insertions) do
      child_items = Enum.flat_map(item.children, &collect_day_item(&1, day))
      [%{"text" => item.text, "bold" => true}] ++ child_items
    else
      []
    end
  end

  defp collect_day_item(_, _), do: []

  # ── Item filtering and insert expansion ──────────────────────────────────────

  defp filter_and_expand_items(items, day, day_tag_names) do
    items
    |> Enum.filter(&matches_tag_structs?(&1, day_tag_names))
    |> Enum.filter(&matches_only_insert?(&1, day.insertions))
    |> Enum.flat_map(&expand_item(&1, day, day_tag_names))
  end

  defp expand_item(%ChecklistItem{type: :insert} = item, day, _day_tag_names) do
    insertion = Enum.find(day.insertions, &(&1.name == item.slot_name))
    force_important = item.important

    case insertion do
      nil ->
        []

      ins ->
        list_items =
          Enum.map(ins.insertion_items, fn nli ->
            case nli.type do
              :sub_checklist ->
                children =
                  Enum.map(nli.children, fn c ->
                    if c.important or c.core_task do
                      %{"text" => c.text, "important" => true}
                    else
                      c.text
                    end
                  end)
                m = %{"text" => nli.text, "items" => children}
                if force_important or nli.important or nli.core_task,
                  do: Map.put(m, "important", true), else: m

              :item ->
                if force_important or nli.important or nli.core_task do
                  %{"text" => nli.text, "important" => true}
                else
                  nli.text
                end
            end
          end)

        if ins.display_name && list_items != [] do
          parent = %{"text" => ins.display_name, "items" => list_items}
          parent = if force_important, do: Map.put(parent, "important", true), else: parent
          [parent]
        else
          list_items
        end
    end
  end

  defp expand_item(%ChecklistItem{type: :sub_checklist} = item, day, day_tag_names) do
    children =
      item.children
      |> Enum.filter(&matches_tag_structs?(&1, day_tag_names))
      |> Enum.filter(&matches_only_insert?(&1, day.insertions))
      |> Enum.flat_map(&expand_item(&1, day, day_tag_names))

    result = %{"text" => item.text, "items" => children}
    result = if item.important or item.core_task, do: Map.put(result, "important", true), else: result
    result = if item.appointment, do: Map.put(result, "appointment", true), else: result
    result = if item.highlight, do: Map.put(result, "highlight", true), else: result
    [result]
  end

  defp expand_item(%ChecklistItem{type: :separator, text: nil}, _day, _day_tag_names), do: ["---"]
  defp expand_item(%ChecklistItem{type: :separator, text: text}, _day, _day_tag_names), do: ["--- #{text} ---"]

  defp expand_item(%ChecklistItem{type: :item} = item, _day, _day_tag_names) do
    text = item.text
    important = item.important or item.core_task

    if important or item.appointment or item.highlight do
      m = %{"text" => text}
      m = if important, do: Map.put(m, "important", true), else: m
      m = if item.appointment, do: Map.put(m, "appointment", true), else: m
      m = if item.highlight, do: Map.put(m, "highlight", true), else: m
      [m]
    else
      [text]
    end
  end

  # ── Tag matching (struct-based) ──────────────────────────────────────────────

  defp matches_tag_structs?(item, day_tag_names) do
    only_names = Enum.map(item.only_tags, & &1.name)
    except_names = Enum.map(item.except_tags, & &1.name)

    pass_only =
      if only_names == [],
        do: true,
        else: Enum.any?(only_names, &MapSet.member?(day_tag_names, &1))

    pass_except =
      if except_names == [],
        do: true,
        else: not Enum.any?(except_names, &MapSet.member?(day_tag_names, &1))

    pass_only and pass_except
  end

  # ── Insertion slot matching ───────────────────────────────────────────────────

  defp matches_only_insert?(%ChecklistItem{only_insert: []}, _insertions), do: true

  defp matches_only_insert?(%ChecklistItem{only_insert: names}, insertions) do
    Enum.any?(names, fn name ->
      Enum.any?(insertions, &(&1.name == name and &1.insertion_items != []))
    end)
  end

  defp matches_only_insert?(_, _), do: true

  # ── Preload guard ────────────────────────────────────────────────────────────

  # If the week's days are not loaded yet (e.g. freshly returned from import_weekly),
  # we attempt a full preload. For in-memory structs (no id), skip.
  defp ensure_preloaded(%Week{id: nil} = week), do: week

  defp ensure_preloaded(%Week{days: %Ecto.Association.NotLoaded{}} = week) do
    Repo.preload(week, [
      :quote,
      week_slots: :items,
      reflection_prompts: [:only_tags, :except_tags],
      days: [
        :tags,
        insertions: :insertion_items,
        schedule: [
          routines: [
            :only_tags,
            :except_tags,
            sections: [
              checklist_items: [
                :only_tags,
                :except_tags,
                children: [:only_tags, :except_tags]
              ],
              hints: [:only_tags, :except_tags]
            ]
          ]
        ]
      ]
    ])
  end

  defp ensure_preloaded(%Week{} = week), do: week

  # ── Date utilities ───────────────────────────────────────────────────────────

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

  def format_date_range(start_date, end_date) do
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
end
