defmodule Sheetwork.Doc.Builder do
  @moduledoc """
  Builds a `%Sheetwork.Doc{}` from a YAML file, a pre-loaded map, or a
  `%Sheetwork.Schema.Week{}` struct.

  The `%Week{}` struct is the canonical in-memory representation for both
  YAML and DB-loaded data. All business logic (tag filtering, insert expansion,
  date formatting) lives in `from_week/1`.

  ## Render path

      DB ──► Repo.preload(Week, deep) ──► from_week ──► %Doc{} ──► Pdf.render
  """

  alias Sheetwork.Doc
  alias Sheetwork.Repo
  alias Sheetwork.{Scheduling, TemplateRoutines}
  alias Sheetwork.Scheduling.ResolvedDay
  alias Sheetwork.Schema.{Week, Day, Container, Routine, Task, ContextTag, ReflectionPrompt, SlotTrack, DefaultDayTag, AppSetting}

  @day_names_long ~w[Monday Tuesday Wednesday Thursday Friday Saturday Sunday]
  @day_names_short ~w[Mon Tue Wed Thu Fri Sat Sun]
  @month_names_long ~w[January February March April May June
                       July August September October November December]
  @month_names_short ~w[Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec]

  @doc """
  Load a YAML file, merge with its `base:` file if present, and build a Doc.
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
  """
  def from_data(%{"template" => "basic"} = data) do
    %Doc{template: "basic", data: data}
  end

  def from_data(%{"template" => "weekly"} = data) do
    week = parse_weekly_data(data)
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
  Build a Doc from a `%Week{}` struct or an integer week id.

  When passed a `%Week{}`, associations must already be preloaded.
  When passed an integer id, loads and preloads from the DB automatically.
  """
  def from_week(%Week{} = week) do
    %Doc{template: "weekly", data: resolve_from_week(week)}
  end

  def from_week(week_id) when is_integer(week_id) do
    week =
      Repo.get!(Week, week_id)
      |> Repo.preload([
        week_slot_containers: [:slot_track, tasks: :children],
        reflection_prompts: [],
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
  Loads all weeks that overlap the range from the DB.
  """
  def from_date_range(%Date{} = start_date, %Date{} = end_date) do
    import Ecto.Query

    weeks =
      Repo.all(from w in Week, where: w.start_date <= ^end_date and w.end_date >= ^start_date)
      |> Repo.preload([
        week_slot_containers: [:slot_track, tasks: :children],
        reflection_prompts: [],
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
      |> Enum.map(&build_day_map/1)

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

  # ── Week resolution ───────────────────────────────────────────────────────────

  defp resolve_from_week(%Week{} = week) do
    resolved = resolve_week(week)

    dates = Enum.map(resolved.days, & &1.day.date)
    col_labels = Enum.map(dates, &format_weekday_long/1)
    all_day_tags = Enum.map(resolved.days, fn rd -> MapSet.to_list(rd.tag_set) end)

    base = week.config || %{}

    days = Enum.map(resolved.days, &build_day_map/1)
    core_habits = Enum.map(resolved.core_habits, &task_to_raw_map/1)
    week_slots = build_week_slots(resolved.week_slots)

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

  # Converts a %ResolvedDay{} to the Typst-format day map.
  defp build_day_map(%ResolvedDay{} = rd) do
    day = rd.day

    layout_pinned = rd.day.layout == "pinned"

    {filtered_items, _, _} =
      Enum.reduce(rd.routines, {[], 0, false}, fn routine, {acc, current_col, pending_break} ->
        routine_col = Map.get(routine, :col_num)
        this_new_col =
          layout_pinned and
            (if routine_col != nil, do: routine_col > current_col, else: pending_break)

        result =
          case routine.kind do
            :hint_block ->
              hints =
                routine.tasks
                |> Enum.filter(&(&1.kind == :hint))
                |> Enum.map(& &1.text)

              if hints == [] do
                []
              else
                hint_map = %{"hint_block" => routine.name, "hints" => hints}
                sep = Enum.find(routine.tasks, &(&1.kind == :separator))
                hint_map = if sep, do: Map.put(hint_map, "separator", sep.text), else: hint_map
                hint_map = if this_new_col, do: Map.put(hint_map, "new_column", true), else: hint_map
                [hint_map]
              end

            _ ->
              items = routine.tasks |> Enum.flat_map(&expand_item/1) |> strip_empty_splits()
              has_real_items = Enum.any?(items, fn
                "---" -> false
                "___" -> false
                s when is_binary(s) -> not String.match?(s, ~r/^---.*---$/)
                %{"tail_separator" => _} -> false
                _ -> true
              end)
              cond do
                has_real_items and routine.name ->
                  sep =
                    cond do
                      Map.get(routine, :highlight) -> %{"text" => "--- #{routine.name} ---", "highlight" => true}
                      Map.get(routine, :important) -> %{"text" => "--- #{routine.name} ---", "important" => true}
                      true -> "--- #{routine.name} ---"
                    end
                  sep = if this_new_col do
                    sep_map = if is_binary(sep), do: %{"text" => sep}, else: sep
                    Map.put(sep_map, "new_column", true)
                  else
                    sep
                  end
                  [sep | items]

                has_real_items ->
                  items

                routine.kind == :delimiter ->
                  # Intentional section terminator — render tail separator even with no real items
                  items

                true ->
                  []
              end
          end

        case result do
          [] -> {acc, current_col, this_new_col}
          items -> {acc ++ items, routine_col || current_col, false}
        end
      end)

    layout = cond do
      rd.day.layout == "crammed" -> "layout-crammed"
      layout_pinned -> "layout-pinned"
      true -> "flow"
    end

    checklist_section = %{
      "layout" => layout,
      "num_cols" => 3,
      "items" => filtered_items
    }

    # agenda_items already computed by Scheduling; convert to string-keyed maps
    day_items =
      Enum.map(rd.agenda_items, fn
        %{bold: true, text: t} -> %{"text" => t, "bold" => true}
        %{text: t} -> %{"text" => t}
      end)

    tag_list = Enum.map(day.context_tags, & &1.name)

    day_map = %{
      "date_long" => format_date_long(day.date),
      "date_short" => format_date_short(day.date),
      "tag_list" => tag_list,
      "checklist_section" => checklist_section
    }

    exclude_agenda = rd.day.exclude_agenda
    if day_items != [] and not exclude_agenda, do: Map.put(day_map, "day_items", day_items), else: day_map
  end

  # ── Item expansion (Typst map format) ────────────────────────────────────────
  # Called on pre-filtered, pre-expanded Task structs from Scheduling.

  defp expand_item(%Task{kind: :item} = item) do
    children = task_children(item)

    if children != [] do
      expanded = Enum.flat_map(children, &expand_item/1)
      result = %{"text" => item.text, "items" => expanded}
      result = if item.important or item.core_task, do: Map.put(result, "important", true), else: result
      result = if item.appointment, do: Map.put(result, "appointment", true), else: result
      result = if item.highlight, do: Map.put(result, "highlight", true), else: result
      [result]
    else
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
  end

  defp expand_item(%Task{kind: :separator, text: nil}), do: ["---"]
  defp expand_item(%Task{kind: :separator, text: text}), do: [%{"tail_separator" => text}]
  defp expand_item(%Task{kind: :spacer}), do: ["___"]
  defp expand_item(_), do: []

  # ── Week slot formatting ──────────────────────────────────────────────────────

  defp build_week_slots([]), do: []

  defp build_week_slots(week_slot_containers) do
    Enum.map(week_slot_containers, fn slot ->
      slot_type = (slot.slot_track && slot.slot_track.name) || ""
      items =
        Enum.map(slot.tasks, fn task ->
          base = %{"text" => task.text}
          base = if task.short_name, do: Map.put(base, "short", task.short_name), else: base
          base = if task.satisfies != [], do: Map.put(base, "tags", Enum.map(task.satisfies, &%{"name" => &1})), else: base
          base
        end)

      %{"slot_type" => slot_type, "items" => items}
    end)
  end

  # ── Helpers ───────────────────────────────────────────────────────────────────

  # Drop any "---" that has no real content between it and the next "---"/tail_separator/end.
  # Prevents empty group splits from appearing adjacent to tail separators or each other
  # when all items in a section are filtered out by tag rules.
  defp strip_empty_splits([]), do: []

  defp strip_empty_splits(["---" | rest]) do
    segment = Enum.take_while(rest, &(&1 != "---"))
    has_real = Enum.any?(segment, fn
      "___" -> false
      %{"tail_separator" => _} -> false
      _ -> true
    end)
    if has_real do
      ["---" | strip_empty_splits(rest)]
    else
      strip_empty_splits(rest)
    end
  end

  defp strip_empty_splits([item | rest]), do: [item | strip_empty_splits(rest)]

  # Safe children accessor — `has_many :children` defaults to NotLoaded on new structs.
  defp task_children(%{children: list}) when is_list(list), do: list
  defp task_children(_), do: []

  defp task_to_raw_map(%Task{kind: :item, text: text, important: important, only_tags: only, except_tags: except}) do
    if only == [] and except == [] and not important do
      text
    else
      item = %{"text" => text}
      item = if important, do: Map.put(item, "important", true), else: item
      item = if only != [], do: Map.put(item, "only", only), else: item
      item = if except != [], do: Map.put(item, "except", except), else: item
      item
    end
  end

  defp task_to_raw_map(%Task{kind: :hint, text: text}), do: text
  defp task_to_raw_map(%Task{kind: :separator, text: nil}), do: "---"
  defp task_to_raw_map(%Task{kind: :separator, text: text}), do: "--- #{text} ---"
  defp task_to_raw_map(%Task{text: text}), do: text

  defp maybe_put_quote(data, %Week{meta: meta}) do
    case meta["quote"] do
      %{"text" => text} = q -> Map.put(data, "quote", %{"text" => text, "author" => q["author"]})
      _ -> data
    end
  end

  # ── Normalization (Ecto boundary) ────────────────────────────────────────────
  # Flattens container.tasks into the virtual tasks field on each routine/insertion/slot
  # so Scheduling receives plain structs with no Ecto container indirection.

  @doc "Fill in virtual (non-persisted) Day structs for any dates in the week that don't have a DB row."
  def fill_virtual_days(week) do
    import Ecto.Query
    existing_dates = MapSet.new(week.days, & &1.date)
    missing_dates = Date.range(week.start_date, week.end_date)
      |> Enum.reject(&MapSet.member?(existing_dates, &1))

    if missing_dates == [] do
      week
    else
      default_day_tags = Repo.all(DefaultDayTag) |> Enum.group_by(& &1.day_of_week, & &1.tag_name)
      default_layout = case Repo.get_by(AppSetting, key: "default_layout") do
        %AppSetting{value: v} when v in ["pinned", "crammed"] -> v
        _ -> nil
      end
      all_tag_names = Map.values(default_day_tags) |> List.flatten() |> Enum.uniq()
      tag_registry = Repo.all(from t in ContextTag, where: t.name in ^all_tag_names) |> Map.new(&{&1.name, &1})
      day_tracks = Repo.all(from st in SlotTrack, where: st.scope == "day")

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

  @doc """
  Normalize a preloaded `%Week{}` and resolve it into a `%ResolvedWeek{}`.

  Convenience entry point for IEx exploration and any caller that has a loaded
  Week struct and wants the fully-resolved scheduling output in one call:

      week = SheetworkWeb.WeekSerializer.load_week("2026-03-09")
      rw = Sheetwork.Doc.Builder.resolve_week(week)
      rw.days |> hd() |> IO.inspect(pretty: true, limit: :infinity)
  """
  def resolve_week(%Week{} = week) do
    # Only hit the DB for template routines when this is a persisted week.
    # In-memory weeks (from from_data) have id: nil and
    # carry YAML-parsed routines already; no DB query needed.
    if week.id do
      week |> fill_virtual_days() |> normalize_week_with_dates() |> Scheduling.resolve_week()
    else
      week |> normalize_week([]) |> Scheduling.resolve_week()
    end
  end

  @doc "Normalize a preloaded `%Week{}` for use with `Sheetwork.Scheduling.resolve_week/1`."
  def normalize_week(week, template_routines \\ []) do
    days = Enum.map(week.days, fn day ->
      # Preserve pre-built routines (in-memory/from_data path); fall back to template_routines.
      routines =
        case day.schedule do
          %{routines: [_ | _] = rs} -> rs
          _ -> template_routines
        end
      insertion_containers = Enum.map(day.insertion_containers, &with_root_tasks/1)
      %{day | schedule: %{routines: routines}, insertion_containers: insertion_containers}
    end)

    reflection_prompts =
      case week.reflection_prompts do
        list when is_list(list) -> list
        _ -> []
      end

    week_slot_containers = (week.week_slot_containers || []) |> Enum.map(&with_root_tasks/1)

    %{week | days: days, week_slot_containers: week_slot_containers, reflection_prompts: reflection_prompts}
  end

  defp normalize_week_with_dates(week) do
    reflection_prompts =
      case week.reflection_prompts do
        list when is_list(list) -> list
        _ -> []
      end

    {days, _cache} = Enum.map_reduce(week.days, %{}, fn day, cache ->
      {template, new_cache} = cached_load_for_date(day.date, cache)
      insertion_containers = Enum.map(day.insertion_containers, &with_root_tasks/1)
      normalized = %{day | schedule: %{routines: template}, insertion_containers: insertion_containers}
      {normalized, new_cache}
    end)

    week_slot_containers = (week.week_slot_containers || []) |> Enum.map(&with_root_tasks/1)

    %{week | days: days, week_slot_containers: week_slot_containers, reflection_prompts: reflection_prompts}
  end

  defp cached_load_for_date(date, cache) do
    case Map.fetch(cache, date) do
      {:ok, routines} -> {routines, cache}
      :error ->
        routines = TemplateRoutines.load_for_date(date)
        {routines, Map.put(cache, date, routines)}
    end
  end

  defp with_root_tasks(%{tasks: tasks} = s) when is_list(tasks) and tasks != [] do
    root = tasks |> Enum.filter(&is_nil(&1.parent_id)) |> Enum.sort_by(& &1.order_key)
    %{s | tasks: root}
  end

  defp with_root_tasks(%{container: %{tasks: tasks}} = s) when is_list(tasks) do
    root = tasks |> Enum.filter(&is_nil(&1.parent_id)) |> Enum.sort_by(& &1.order_key)
    %{s | tasks: root}
  end

  defp with_root_tasks(s), do: %{s | tasks: []}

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

  @doc "Format a date range as a human-readable string (e.g. \"March 9-15, 2026\" or \"March 30 to April 5, 2026\")."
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

  # ── In-memory weekly parse (no DB) ───────────────────────────────────────────
  # Used by from_data/1 for the "weekly" template path (tests + yaml-file rendering).

  @day_abbrevs ~w[mon tue wed thu fri sat sun]
  @behavioral_tags ~w[layout-pinned layout-crammed exclude-agenda]

  defp parse_weekly_data(data) do
    dates = parse_generate_dates(data["week_date_range"])
    day_config = data["days"] || data["day_tags"] || %{}
    tag_map = parse_collect_tags(dates, day_config)

    days = Enum.map(dates, fn date -> parse_build_day(date, data, day_config, tag_map) end)

    meta =
      case {get_in(data, ["quote", "text"]), get_in(data, ["quote", "author"])} do
        {nil, nil} -> %{}
        {text, author} -> %{"quote" => %{"text" => text, "author" => author}}
      end

    reflection_prompts = parse_build_reflection_prompts(data["reflection_items"] || [], tag_map)

    %Week{
      start_date: List.first(dates),
      end_date:   List.last(dates),
      meta:       meta,
      config:     %{},
      days:       days,
      reflection_prompts: reflection_prompts,
      week_slot_containers: []
    }
  end

  defp parse_generate_dates(%{"start" => s, "end" => e}) do
    Date.range(parse_date(s), parse_date(e)) |> Enum.to_list()
  end

  defp parse_date(%Date{} = d), do: d
  defp parse_date(v) when is_binary(v), do: Date.from_iso8601!(v)
  defp parse_date(v), do: Date.from_iso8601!(to_string(v))

  defp parse_collect_tags(dates, day_config) do
    names =
      (parse_auto_tag_names(dates) ++ parse_custom_tag_names(day_config))
      |> Enum.reject(&(&1 in @behavioral_tags))
      |> Enum.uniq()
    Map.new(names, fn n -> {n, %ContextTag{name: n}} end)
  end

  defp parse_auto_tag_names(dates) do
    Enum.flat_map(dates, fn date ->
      dow = Date.day_of_week(date)
      [Enum.at(@day_abbrevs, dow - 1), if(dow >= 6, do: "weekend", else: "weekday")]
    end)
  end

  defp parse_custom_tag_names(day_config) do
    Enum.flat_map(day_config, fn {_k, v} ->
      case v do
        %{"tags" => tags} -> List.wrap(tags)
        list when is_list(list) -> list
        str when is_binary(str) -> [str]
        _ -> []
      end
    end)
  end

  defp parse_build_day(date, data, day_config, tag_map) do
    dow = Date.day_of_week(date)
    abbrev = Enum.at(@day_abbrevs, dow - 1)

    raw_tag_names = parse_day_tag_names(date, day_config)
    {behavioral, context_tag_names} = Enum.split_with(raw_tag_names, &(&1 in @behavioral_tags))
    day_tags = Enum.map(context_tag_names, &Map.fetch!(tag_map, &1))

    layout = cond do
      "layout-pinned" in behavioral -> "pinned"
      "layout-crammed" in behavioral -> "crammed"
      true -> nil
    end

    %Day{
      date:           date,
      day_of_week:    dow,
      layout:         layout,
      exclude_agenda: "exclude-agenda" in behavioral,
      context_tags:   day_tags,
      insertion_containers: build_day_insertions(abbrev, day_config),
      schedule:       parse_build_schedule(data, tag_map)
    }
  end

  defp parse_day_tag_names(date, day_config) do
    dow = Date.day_of_week(date)
    abbrev = Enum.at(@day_abbrevs, dow - 1)
    base = [abbrev, if(dow >= 6, do: "weekend", else: "weekday")]

    custom_raw = Map.get(day_config, abbrev, [])
    custom =
      case custom_raw do
        %{"tags" => t} -> List.wrap(t)
        list when is_list(list) -> list
        str when is_binary(str) -> [str]
        _ -> []
      end

    Enum.reduce(custom, base, fn tag, acc ->
      if tag in acc, do: acc, else: acc ++ [tag]
    end)
  end

  # Build insertion containers from the "days" / "day_tags" config map.
  # Each entry may have an "insertions" key listing slot names + items.
  defp build_day_insertions(abbrev, day_config) do
    day_cfg = Map.get(day_config, abbrev, %{})
    insertions =
      case day_cfg do
        %{"insertions" => ins} -> List.wrap(ins)
        _ -> []
      end

    Enum.map(insertions, fn ins ->
      tasks =
        List.wrap(ins["items"] || [])
        |> Enum.with_index(1)
        |> Enum.map(fn {item, pos} ->
          text = if is_binary(item), do: item, else: item["text"] || ""
          %Task{kind: :item, order_key: Task.order_key(pos), text: text, only_tags: [], except_tags: [], children: []}
        end)
      %{slot_track: %{name: ins["insertion"]}, tasks: tasks, kind: "insertion"}
    end)
  end

  defp parse_build_schedule(data, tag_map) do
    routines =
      []
      |> parse_maybe_core_habits(data["core_habits"], tag_map)
      |> parse_add_routines(get_in(data, ["daily_checklist_section", "routines"]) || [], tag_map)
      |> Enum.with_index(1)
      |> Enum.map(fn {r, pos} -> %{r | position: pos} end)

    %{routines: routines}
  end

  defp parse_maybe_core_habits(acc, nil, _), do: acc
  defp parse_maybe_core_habits(acc, [], _), do: acc
  defp parse_maybe_core_habits(acc, items, tag_map) do
    tasks = TemplateRoutines.build_tasks(items, tag_map)
    acc ++ [%Routine{position: 0, name: "Core Habits", kind: :core_habits, only_tags: [], except_tags: [], tasks: tasks}]
  end

  defp parse_add_routines(acc, raw, tag_map) do
    daily =
      raw
      |> Enum.reject(fn r ->
        is_map(r) and Map.has_key?(r, "insert") and
          not Map.has_key?(r, "name") and not Map.has_key?(r, "routine") and not Map.has_key?(r, "hint_block")
      end)
      |> Enum.map(&TemplateRoutines.build_daily_routine(&1, tag_map))

    acc ++ daily
  end

  defp parse_build_reflection_prompts(items, _tag_map) do
    items
    |> Enum.with_index(1)
    |> Enum.map(fn {item, pos} ->
      case item do
        text when is_binary(text) ->
          %ReflectionPrompt{position: pos, text: text, only_tags: [], except_tags: []}
        %{"text" => text} = m ->
          %ReflectionPrompt{position: pos, text: text,
            only_tags: List.wrap(m["only"]), except_tags: List.wrap(m["except"])}
      end
    end)
  end

end
