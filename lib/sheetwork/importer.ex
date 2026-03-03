defmodule Sheetwork.Importer do
  @moduledoc """
  YAML → in-memory struct tree, and optionally → DB.

  ## API

      # Build in-memory struct tree (no DB). Used by Doc.Builder.from_yaml_file and live preview.
      {:ok, week} = Sheetwork.Importer.parse_weekly(path, root_dir: ws_root)

      # Persist to DB. Calls parse_weekly internally then inserts via Ecto.Multi.
      {:ok, week} = Sheetwork.Importer.import_weekly(path, root_dir: ws_root)

  Returned `%Week{}` structs contain full preloaded associations in both cases.
  DB-persisted structs additionally carry integer IDs.
  """

  alias Sheetwork.Repo
  alias Sheetwork.Schema.{
    Week, Day, DailySchedule, Routine, Section,
    ChecklistItem, Hint, Insertion, Tag, Quote, ReflectionPrompt,
    WeekSlot, WeekSlotItem
  }

  import Ecto.Query

  @day_abbrevs ~w[mon tue wed thu fri sat sun]

  # ── Public API ───────────────────────────────────────────────────────────────

  @doc """
  Parse a weekly YAML file into an in-memory struct tree.

  Returns `{:ok, %Week{}}` with fully populated associations (no DB ids).
  """
  def parse_weekly(path, opts \\ []) do
    root_dir = Keyword.get(opts, :root_dir, Path.dirname(path))
    data = load_and_merge(path, root_dir)
    parse_weekly_map(data)
  rescue
    e -> {:error, e}
  end

  @doc """
  Build an in-memory `%Week{}` struct tree from a pre-merged data map.

  Useful when data is already loaded (e.g. by `Builder.from_data/1` for testing).
  """
  def parse_weekly_map(data) when is_map(data) do
    {:ok, build_week_struct(data)}
  rescue
    e -> {:error, e}
  end

  @doc """
  Import a weekly YAML file into the database.

  Calls `parse_weekly/2` then persists all records atomically via `Ecto.Multi`.
  Returns `{:ok, %Week{id: ...}}` with DB ids set.
  """
  def import_weekly(path, opts \\ []) do
    with {:ok, week} <- parse_weekly(path, opts) do
      persist_week(week)
    end
  end

  # ── YAML loading ─────────────────────────────────────────────────────────────

  defp load_and_merge(path, root_dir) do
    data = YamlElixir.read_from_file!(path)

    case data["base"] do
      nil ->
        data

      base_rel ->
        base_path = Path.join(root_dir, base_rel)
        base_data = YamlElixir.read_from_file!(base_path)
        deep_merge(base_data, data)
    end
  end

  # Recursive deep merge: if both values for a key are maps, recurse.
  # This lets instance files patch nested config (e.g. slot_types.dance_practice.target)
  # without clobbering sibling keys like tags or scope.
  defp deep_merge(base, override) do
    Map.merge(base, override, fn _key, base_val, override_val ->
      if is_map(base_val) and is_map(override_val) do
        deep_merge(base_val, override_val)
      else
        override_val
      end
    end)
  end

  # ── Struct building ──────────────────────────────────────────────────────────

  defp build_week_struct(data) do
    dates = generate_dates(data["week_date_range"])
    day_tags_config = data["day_tags"] || %{}

    tag_map = collect_all_tags(data, dates, day_tags_config)

    config = extract_template_config(data)

    days =
      Enum.map(dates, fn date ->
        build_day_struct(date, data, day_tags_config, tag_map)
      end)

    quote =
      case {get_in(data, ["quote", "text"]), get_in(data, ["quote", "author"])} do
        {nil, nil} -> nil
        {text, author} -> %Quote{text: text, author: author}
      end

    reflection_prompts = build_reflection_prompts(data["reflection_items"] || [], tag_map)

    week_slots = build_week_slots(data)

    %Week{
      start_date: List.first(dates),
      end_date: List.last(dates),
      quote: quote,
      config: config,
      days: days,
      reflection_prompts: reflection_prompts,
      week_slots: week_slots
    }
  end

  # Fields that are purely template-level display config (not per-day computed).
  # Stored in Week.config so from_week can reconstruct a complete Doc.data.
  @config_keys ~w[blanklist_width reflection_item_height week_date_range]

  defp extract_template_config(data) do
    base = Map.take(data, @config_keys)
    slot_types = data["slot_types"] || %{}
    if slot_types == %{}, do: base, else: Map.put(base, "slot_types", slot_types)
  end

  # ── Week slots ───────────────────────────────────────────────────────────────

  # Build WeekSlot structs for all week-scoped slot_types that appear in `data`.
  # week-suggestions slots are sourced from data["suggestions"][slot_type];
  # plain week slots are sourced from data[slot_type].
  defp build_week_slots(data) do
    slot_types = data["slot_types"] || %{}

    slot_types
    |> Enum.filter(fn {_name, cfg} -> Map.get(cfg, "scope") in ["week", "week-suggestions"] end)
    |> Enum.with_index(1)
    |> Enum.flat_map(fn {{slot_type, cfg}, pos} ->
      items_source =
        case cfg["scope"] do
          "week-suggestions" -> get_in(data, ["suggestions", slot_type])
          _                  -> data[slot_type]
        end

      case items_source do
        nil -> []
        items when is_list(items) -> [build_week_slot(slot_type, items, pos)]
        items when is_map(items) ->
          # Dict-of-lists format (e.g. inbox containing sub-keys): flatten while
          # preserving the sub-key name in short_name for grouped display.
          section_items =
            Enum.flat_map(items, fn {section, vals} ->
              List.wrap(vals) |> Enum.map(&{section, &1})
            end)
          if section_items == [],
            do: [],
            else: [build_sectioned_week_slot(slot_type, section_items, pos)]
        _ -> []
      end
    end)
  end

  defp build_week_slot(slot_type, items, position) do
    slot_items =
      items
      |> Enum.with_index(1)
      |> Enum.map(fn {item, pos} ->
        case item do
          text when is_binary(text) ->
            %WeekSlotItem{position: pos, text: text, tags: [], short_name: nil}

          %{} = m ->
            text = m["text"] || m["name"]
            short = m["short"]
            raw_tags = List.wrap(m["tags"])
            tags = Enum.map(raw_tags, fn t -> %{"name" => t} end)
            %WeekSlotItem{position: pos, text: text, short_name: short, tags: tags}
        end
      end)

    %WeekSlot{slot_type: slot_type, position: position, items: slot_items}
  end

  # Like build_week_slot but items come pre-paired with their section name,
  # which is stored in short_name for grouped display.
  defp build_sectioned_week_slot(slot_type, section_items, position) do
    slot_items =
      section_items
      |> Enum.with_index(1)
      |> Enum.map(fn {{section, item}, pos} ->
        case item do
          text when is_binary(text) ->
            %WeekSlotItem{position: pos, text: text, short_name: section, tags: []}

          %{} = m ->
            text = m["text"] || m["name"]
            raw_tags = List.wrap(m["tags"])
            tags = Enum.map(raw_tags, fn t -> %{"name" => t} end)
            %WeekSlotItem{position: pos, text: text, short_name: section, tags: tags}
        end
      end)

    %WeekSlot{slot_type: slot_type, position: position, items: slot_items}
  end

  defp build_day_struct(date, data, day_tags_config, tag_map) do
    dow = Date.day_of_week(date)
    abbrev = Enum.at(@day_abbrevs, dow - 1)

    day_tag_names = compute_day_tag_names(date, day_tags_config)
    day_tags = Enum.map(day_tag_names, &Map.fetch!(tag_map, &1))

    insertions = build_insertions(abbrev, day_tags_config)
    schedule = build_schedule(data, tag_map)

    %Day{
      date: date,
      day_of_week: dow,
      tags: day_tags,
      insertions: insertions,
      schedule: schedule
    }
  end

  # ── Tag collection ───────────────────────────────────────────────────────────

  # Builds a map of %{name => %Tag{}} for every tag name encountered anywhere
  # in the document: auto-tags, per-day custom tags, item only/except values.
  defp collect_all_tags(data, dates, day_tags_config) do
    names =
      []
      |> add_auto_tags(dates)
      |> add_day_custom_tags(day_tags_config)
      |> add_routine_tags(data["daily_checklist_section"]["routines"] || [])
      |> add_item_tags(data["core_habits"] || [])
      |> add_hint_tags(data["reflection_items"] || [])
      |> Enum.uniq()

    Map.new(names, fn name -> {name, %Tag{name: name, label: title_case(name)}} end)
  end

  defp add_auto_tags(acc, dates) do
    auto =
      Enum.flat_map(dates, fn date ->
        dow = Date.day_of_week(date)
        abbrev = Enum.at(@day_abbrevs, dow - 1)
        weekend = dow >= 6
        [abbrev, if(weekend, do: "weekend", else: "weekday")]
      end)

    acc ++ auto
  end

  defp add_day_custom_tags(acc, day_tags_config) do
    custom =
      Enum.flat_map(day_tags_config, fn {_abbrev, val} ->
        case val do
          %{"tags" => tags} -> List.wrap(tags)
          list when is_list(list) -> list
          str when is_binary(str) -> [str]
          _ -> []
        end
      end)

    acc ++ custom
  end

  defp add_routine_tags(acc, routines) do
    tags =
      Enum.flat_map(routines, fn routine ->
        routine_tags = List.wrap(routine["only"]) ++ List.wrap(routine["except"])
        item_tags = add_item_tags([], routine["items"] || [])
        hint_tags = add_hint_tags([], routine["hints"] || [])
        routine_tags ++ item_tags ++ hint_tags
      end)

    acc ++ tags
  end

  defp add_item_tags(acc, items) do
    tags =
      Enum.flat_map(items, fn
        item when is_binary(item) ->
          []

        %{"items" => sub} = item ->
          List.wrap(item["only"]) ++
            List.wrap(item["except"]) ++
            add_item_tags([], sub)

        item when is_map(item) ->
          List.wrap(item["only"]) ++ List.wrap(item["except"])
      end)

    acc ++ tags
  end

  defp add_hint_tags(acc, items) do
    tags =
      Enum.flat_map(items, fn
        item when is_binary(item) -> []
        item when is_map(item) -> List.wrap(item["only"]) ++ List.wrap(item["except"])
      end)

    acc ++ tags
  end

  # ── Day tag computation ──────────────────────────────────────────────────────

  # Returns ordered list of tag names for a given day (same logic as Doc.Tags.compute_day_tags).
  defp compute_day_tag_names(%Date{} = date, day_tags_config) do
    dow = Date.day_of_week(date)
    abbrev = Enum.at(@day_abbrevs, dow - 1)
    is_weekend = dow >= 6

    base = [abbrev, if(is_weekend, do: "weekend", else: "weekday")]

    custom_raw = Map.get(day_tags_config, abbrev, [])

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

  # ── Insertions ───────────────────────────────────────────────────────────────

  defp build_insertions(abbrev, day_tags_config) do
    entry = Map.get(day_tags_config, abbrev, [])

    case entry do
      %{"insertions" => insertions} when is_list(insertions) ->
        insertions
        |> Enum.with_index(1)
        |> Enum.map(fn {ins, pos} ->
          name = ins["insertion"]
          build_insertion(name, Map.delete(ins, "insertion"), pos)
        end)

      _ ->
        []
    end
  end

  defp build_insertion(name, val, _pos) do
    {display_name, items} =
      case val do
        %{"name" => dn, "items" => items} -> {dn, List.wrap(items)}
        %{"name" => dn} -> {dn, []}
        %{"items" => items} -> {nil, List.wrap(items)}
        list when is_list(list) -> {nil, list}
        str when is_binary(str) -> {nil, [str]}
        nil -> {nil, []}
        _ -> {nil, []}
      end

    insertion_items =
      items
      |> Enum.with_index(1)
      |> Enum.map(fn {item, pos} ->
        # Normalize "name" → "text" so both keys work as the item text field.
        item = if is_map(item) and not Map.has_key?(item, "text") and Map.has_key?(item, "name"),
          do: Map.put(item, "text", item["name"]),
          else: item

        case item do
          text when is_binary(text) ->
            %ChecklistItem{type: :item, position: pos, text: text,
                           tags: [], only_tags: [], except_tags: [], children: []}

          %{"text" => text, "items" => sub_items} = m ->
            children =
              sub_items
              |> Enum.with_index(1)
              |> Enum.map(fn
                {s, p} when is_binary(s) ->
                  %ChecklistItem{type: :item, position: p, text: s,
                                 tags: [], only_tags: [], except_tags: [], children: []}
                {sm, p} when is_map(sm) ->
                  t = sm["text"] || sm["name"]
                  %ChecklistItem{
                    type:        :item,
                    position:    p,
                    text:        t,
                    important:   Map.get(sm, "important", false),
                    appointment: Map.get(sm, "appointment", false),
                    core_task:   Map.get(sm, "core_task", false),
                    highlight:   Map.get(sm, "highlight", false),
                    tags:        parse_semantic_tags(Map.get(sm, "tags")),
                    short_name:  sm["short"],
                    only_tags: [], except_tags: [], children: []
                  }
              end)
            %ChecklistItem{
              type:        :sub_checklist,
              position:    pos,
              text:        text,
              important:   Map.get(m, "important", false),
              appointment: Map.get(m, "appointment", false),
              core_task:   Map.get(m, "core_task", false),
              highlight:   Map.get(m, "highlight", false),
              tags:        parse_semantic_tags(Map.get(m, "tags")),
              short_name:  m["short"],
              only_tags: [], except_tags: [], children: children
            }

          %{"text" => text} = m ->
            %ChecklistItem{
              type:        :item,
              position:    pos,
              text:        text,
              important:   Map.get(m, "important", false),
              appointment: Map.get(m, "appointment", false),
              core_task:   Map.get(m, "core_task", false),
              highlight:   Map.get(m, "highlight", false),
              tags:        parse_semantic_tags(Map.get(m, "tags")),
              short_name:  m["short"],
              only_tags: [], except_tags: [], children: []
            }
        end
      end)

    %Insertion{
      name: name,
      display_name: display_name,
      insertion_items: insertion_items
    }
  end

  # ── Schedule / sections / items ──────────────────────────────────────────────

  defp build_schedule(data, tag_map) do
    routines =
      []
      |> maybe_add_core_habits_routine(data["core_habits"], tag_map)
      |> add_daily_routines(data["daily_checklist_section"]["routines"] || [], tag_map)
      |> Enum.with_index(1)
      |> Enum.map(fn {r, pos} -> %{r | position: pos} end)

    %DailySchedule{routines: routines}
  end

  defp maybe_add_core_habits_routine(acc, nil, _tag_map), do: acc
  defp maybe_add_core_habits_routine(acc, [], _tag_map), do: acc

  defp maybe_add_core_habits_routine(acc, items, tag_map) do
    section = %Section{
      position: 1,
      type: :checklist,
      name: "Core Habits",
      checklist_items: build_checklist_items(items, tag_map),
      hints: []
    }

    acc ++ [%Routine{position: 0, name: "Core Habits", only_tags: [], except_tags: [], sections: [section]}]
  end

  defp add_daily_routines(acc, routines_raw, tag_map) do
    daily =
      routines_raw
      |> Enum.reject(fn r ->
        is_map(r) and Map.has_key?(r, "insert") and
          not Map.has_key?(r, "name") and
          not Map.has_key?(r, "routine") and
          not Map.has_key?(r, "hint_block")
      end)
      |> Enum.map(&build_daily_routine(&1, tag_map))

    acc ++ daily
  end

  defp build_daily_routine(%{"hint_block" => name} = r, tag_map) do
    hints = build_hints(List.wrap(r["hints"] || []), tag_map)
    section = %Section{position: 1, type: :hint, name: nil, checklist_items: [], hints: hints}

    %Routine{
      position: 0,
      name: name,
      kind: :hint_block,
      separator: r["separator"],
      only_tags: resolve_tags(r["only"] || [], tag_map),
      except_tags: resolve_tags(r["except"] || [], tag_map),
      sections: [section]
    }
  end

  defp build_daily_routine(r, tag_map) do
    all_items = r["items"] || []

    section = %Section{
      position: 1,
      type: :checklist,
      name: nil,
      checklist_items: build_checklist_items(all_items, tag_map),
      hints: []
    }

    %Routine{
      position: 0,
      name: r["routine"] || r["name"],
      kind: :routine,
      separator: nil,
      only_tags: resolve_tags(r["only"] || [], tag_map),
      except_tags: resolve_tags(r["except"] || [], tag_map),
      sections: [section]
    }
  end


  defp build_reflection_prompts(items, tag_map) do
    items
    |> Enum.with_index(1)
    |> Enum.map(fn {item, pos} ->
      case item do
        text when is_binary(text) ->
          %ReflectionPrompt{position: pos, text: text, only_tags: [], except_tags: []}

        %{"text" => text} = m ->
          %ReflectionPrompt{
            position: pos,
            text: text,
            only_tags: resolve_tags(Map.get(m, "only", []), tag_map),
            except_tags: resolve_tags(Map.get(m, "except", []), tag_map)
          }
      end
    end)
  end

  # ── ChecklistItem building ────────────────────────────────────────────────────

  defp build_checklist_items(items, tag_map) do
    items
    |> Enum.with_index(1)
    |> Enum.map(fn {item, pos} -> build_checklist_item(item, pos, tag_map) end)
  end

  # "---" string → anonymous :separator
  defp build_checklist_item("---", pos, _tag_map) do
    %ChecklistItem{position: pos, type: :separator, only_tags: [], except_tags: [], children: []}
  end

  # Plain string → :item
  defp build_checklist_item(text, pos, _tag_map) when is_binary(text) do
    %ChecklistItem{
      position: pos,
      type: :item,
      text: text,
      important: false,
      only_tags: [],
      except_tags: [],
      children: []
    }
  end

  # Dict with type: separator → named :separator (label from `name` or `text`)
  defp build_checklist_item(%{"type" => "separator"} = item, pos, tag_map) do
    label = item["name"] || item["text"]
    %ChecklistItem{
      position: pos,
      type: :separator,
      text: label,
      only_tags: resolve_tags(Map.get(item, "only", []), tag_map),
      except_tags: resolve_tags(Map.get(item, "except", []), tag_map),
      children: []
    }
  end

  # Dict with separator key → named :separator (e.g. `separator: Bedtime`)
  defp build_checklist_item(%{"separator" => label} = item, pos, tag_map) do
    %ChecklistItem{
      position: pos,
      type: :separator,
      text: if(label == true, do: nil, else: label),
      only_tags: resolve_tags(Map.get(item, "only", []), tag_map),
      except_tags: resolve_tags(Map.get(item, "except", []), tag_map),
      children: []
    }
  end

  # Dict with text "---" → anonymous :separator (can carry only/except for tag filtering)
  defp build_checklist_item(%{"text" => "---"} = item, pos, tag_map) do
    %ChecklistItem{
      position: pos,
      type: :separator,
      only_tags: resolve_tags(Map.get(item, "only", []), tag_map),
      except_tags: resolve_tags(Map.get(item, "except", []), tag_map),
      children: []
    }
  end

  # Dict with insert but no text → :insert
  defp build_checklist_item(%{"insert" => slot_name} = item, pos, tag_map)
       when not is_map_key(item, "text") do
    %ChecklistItem{
      position: pos,
      type: :insert,
      slot_name: slot_name,
      important: Map.get(item, "important", false),
      only_tags: resolve_tags(Map.get(item, "only", []), tag_map),
      except_tags: resolve_tags(Map.get(item, "except", []), tag_map),
      children: []
    }
  end

  # Dict with text + sub-items → :sub_checklist
  defp build_checklist_item(%{"text" => text, "items" => sub_items} = item, pos, tag_map) do
    children = build_checklist_items(sub_items, tag_map)

    %ChecklistItem{
      position:    pos,
      type:        :sub_checklist,
      text:        text,
      important:   Map.get(item, "important", false),
      appointment: Map.get(item, "appointment", false),
      core_task:   Map.get(item, "core_task", false),
      highlight:   Map.get(item, "highlight", false),
      only_insert: Map.get(item, "only_insert", []) |> List.wrap(),
      only_tags:   resolve_tags(Map.get(item, "only", []), tag_map),
      except_tags: resolve_tags(Map.get(item, "except", []), tag_map),
      children:    children
    }
  end

  # Dict with text (and possibly only/except) → :item
  defp build_checklist_item(%{"text" => text} = item, pos, tag_map) do
    %ChecklistItem{
      position:    pos,
      type:        :item,
      text:        text,
      important:   Map.get(item, "important", false),
      appointment: Map.get(item, "appointment", false),
      core_task:   Map.get(item, "core_task", false),
      highlight:   Map.get(item, "highlight", false),
      only_insert: Map.get(item, "only_insert", []) |> List.wrap(),
      only_tags:   resolve_tags(Map.get(item, "only", []), tag_map),
      except_tags: resolve_tags(Map.get(item, "except", []), tag_map),
      children:    []
    }
  end

  # ── Hint building ─────────────────────────────────────────────────────────────

  defp build_hints(items, tag_map) do
    items
    |> Enum.with_index(1)
    |> Enum.map(fn {item, pos} -> build_hint(item, pos, tag_map) end)
  end

  defp build_hint(text, pos, _tag_map) when is_binary(text) do
    %Hint{position: pos, text: text, only_tags: [], except_tags: []}
  end

  defp build_hint(%{"text" => text} = item, pos, tag_map) do
    %Hint{
      position: pos,
      text: text,
      only_tags: resolve_tags(Map.get(item, "only", []), tag_map),
      except_tags: resolve_tags(Map.get(item, "except", []), tag_map)
    }
  end

  # ── Helpers ──────────────────────────────────────────────────────────────────

  # Converts a YAML tags list ["movie", "dance-practice"] into
  # the structured format [%{"name" => "movie"}, %{"name" => "dance-practice"}]
  # stored in the tags JSONB column.
  defp parse_semantic_tags(nil), do: []
  defp parse_semantic_tags([]), do: []
  defp parse_semantic_tags(tags) when is_list(tags) do
    Enum.map(tags, fn
      t when is_binary(t) -> %{"name" => t}
      %{"name" => _} = m -> m
    end)
  end

  defp resolve_tags(tag_names, tag_map) do
    tag_names
    |> List.wrap()
    |> Enum.flat_map(fn name ->
      case Map.fetch(tag_map, name) do
        {:ok, tag} -> [tag]
        :error -> []
      end
    end)
  end

  defp title_case(slug) do
    slug
    |> String.split("-")
    |> Enum.map(&String.capitalize/1)
    |> Enum.join(" ")
  end

  defp generate_dates(%{"start" => start_val, "end" => end_val}) do
    start_date = parse_date(start_val)
    end_date = parse_date(end_val)
    Date.range(start_date, end_date) |> Enum.to_list()
  end

  defp parse_date(%Date{} = d), do: d
  defp parse_date(val) when is_binary(val), do: Date.from_iso8601!(val)
  defp parse_date(val), do: Date.from_iso8601!(to_string(val))

  # ── DB persistence ───────────────────────────────────────────────────────────

  defp persist_week(%Week{} = week) do
    Ecto.Multi.new()
    |> Ecto.Multi.run(:delete_existing, fn _repo, _changes ->
      {count, _} = Repo.delete_all(from w in Week, where: w.start_date == ^week.start_date)
      {:ok, count}
    end)
    |> Ecto.Multi.run(:tags, fn _repo, _changes ->
      upsert_tags(collect_tag_structs(week))
    end)
    |> Ecto.Multi.run(:week, fn _repo, _changes ->
      Repo.insert(%Week{
        start_date: week.start_date,
        end_date: week.end_date,
        config: week.config
      })
    end)
    |> Ecto.Multi.run(:quote, fn _repo, %{week: saved_week} ->
      case week.quote do
        nil ->
          {:ok, nil}

        %Quote{text: text, author: author} ->
          Repo.insert(%Quote{week_id: saved_week.id, text: text, author: author})
      end
    end)
    |> Ecto.Multi.run(:reflection_prompts, fn _repo, %{week: saved_week, tags: tag_map} ->
      prompts =
        Enum.map(week.reflection_prompts || [], fn prompt ->
          persist_reflection_prompt(prompt, saved_week.id, tag_map)
        end)

      {:ok, prompts}
    end)
    |> Ecto.Multi.run(:days, fn _repo, %{week: saved_week, tags: tag_map} ->
      days =
        Enum.map(week.days, fn day ->
          persist_day(day, saved_week.id, tag_map)
        end)

      {:ok, days}
    end)
    |> Ecto.Multi.run(:week_slots, fn _repo, %{week: saved_week} ->
      slots =
        Enum.map(week.week_slots || [], fn slot ->
          persist_week_slot(slot, saved_week.id)
        end)

      {:ok, slots}
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{week: saved_week, quote: saved_quote, reflection_prompts: prompts, days: days, week_slots: slots}} ->
        {:ok, %{saved_week | quote: saved_quote, reflection_prompts: prompts, days: days, week_slots: slots}}

      {:error, _step, reason, _changes} ->
        {:error, reason}
    end
  end

  defp collect_tag_structs(%Week{days: days, reflection_prompts: prompts}) do
    prompt_tags = Enum.flat_map(prompts, fn p -> p.only_tags ++ p.except_tags end)

    day_tags =
      Enum.flat_map(days, fn day ->
        item_tags =
          case day.schedule do
            %DailySchedule{routines: routines} ->
              Enum.flat_map(routines, fn routine ->
                Enum.flat_map(routine.sections, fn section ->
                  item_t = Enum.flat_map(section.checklist_items, &item_tags/1)
                  hint_t = Enum.flat_map(section.hints, &hint_tags/1)
                  item_t ++ hint_t
                end)
              end)

            _ ->
              []
          end

        day.tags ++ item_tags
      end)

    prompt_tags ++ day_tags
  end

  defp item_tags(%ChecklistItem{only_tags: o, except_tags: e, children: c}) do
    o ++ e ++ Enum.flat_map(c, &item_tags/1)
  end

  defp hint_tags(%Hint{only_tags: o, except_tags: e}), do: o ++ e

  defp upsert_tags(tag_structs) do
    names = tag_structs |> Enum.map(& &1.name) |> Enum.uniq()

    rows =
      Enum.map(names, fn name ->
        tag = Enum.find(tag_structs, &(&1.name == name))
        now = DateTime.utc_now() |> DateTime.truncate(:second)
        %{name: name, label: tag.label, inserted_at: now, updated_at: now}
      end)

    Repo.insert_all(Tag, rows,
      on_conflict: {:replace, [:label, :updated_at]},
      conflict_target: :name
    )

    tags = Repo.all(from t in Tag, where: t.name in ^names)
    tag_map = Map.new(tags, &{&1.name, &1})
    {:ok, tag_map}
  end

  defp persist_week_slot(%WeekSlot{} = slot, week_id) do
    {:ok, saved_slot} =
      Repo.insert(%WeekSlot{
        week_id: week_id,
        slot_type: slot.slot_type,
        position: slot.position
      })

    items =
      Enum.map(slot.items, fn item ->
        persist_week_slot_item(item, saved_slot.id)
      end)

    %{saved_slot | items: items}
  end

  defp persist_week_slot_item(%WeekSlotItem{} = item, week_slot_id) do
    {:ok, saved} =
      Repo.insert(%WeekSlotItem{
        week_slot_id: week_slot_id,
        position: item.position,
        text: item.text,
        short_name: item.short_name,
        tags: item.tags || []
      })

    saved
  end

  defp persist_day(%Day{} = day, week_id, tag_map) do
    {:ok, saved_day} =
      Repo.insert(%Day{
        date: day.date,
        day_of_week: day.day_of_week,
        week_id: week_id
      })

    # Insert day_tags join rows
    day_tag_rows =
      Enum.map(day.tags, fn tag ->
        %{day_id: saved_day.id, tag_id: tag_map[tag.name].id}
      end)

    Repo.insert_all("day_tags", day_tag_rows)

    # Insertions
    insertions =
      Enum.map(day.insertions, fn ins ->
        persist_insertion(ins, saved_day.id)
      end)

    # Schedule
    {:ok, saved_schedule} = Repo.insert(%DailySchedule{day_id: saved_day.id})

    routines =
      Enum.map(day.schedule.routines, fn routine ->
        persist_routine(routine, saved_schedule.id, tag_map)
      end)

    %{
      saved_day
      | insertions: insertions,
        schedule: %{saved_schedule | routines: routines}
    }
  end

  defp persist_reflection_prompt(%ReflectionPrompt{} = prompt, week_id, tag_map) do
    {:ok, saved} =
      Repo.insert(%ReflectionPrompt{
        position: prompt.position,
        text: prompt.text,
        week_id: week_id
      })

    insert_join_tags("reflection_prompt_only_tags", :reflection_prompt_id, saved.id, prompt.only_tags, tag_map)
    insert_join_tags("reflection_prompt_except_tags", :reflection_prompt_id, saved.id, prompt.except_tags, tag_map)

    %{saved | only_tags: resolve_saved_tags(prompt.only_tags, tag_map),
              except_tags: resolve_saved_tags(prompt.except_tags, tag_map)}
  end

  defp persist_insertion(%Insertion{} = ins, day_id) do
    {:ok, saved_ins} =
      Repo.insert(%Insertion{
        name: ins.name,
        display_name: ins.display_name,
        day_id: day_id
      })

    items =
      Enum.map(ins.insertion_items, fn item ->
        persist_insertion_item(item, saved_ins.id)
      end)

    %{saved_ins | insertion_items: items}
  end

  defp persist_insertion_item(%ChecklistItem{type: :sub_checklist} = item, insertion_id) do
    {:ok, saved} =
      Repo.insert(%ChecklistItem{
        position:     item.position,
        type:         item.type,
        text:         item.text,
        important:    item.important,
        appointment:  item.appointment,
        core_task:    item.core_task,
        highlight:    item.highlight,
        tags:         item.tags || [],
        short_name:   item.short_name,
        insertion_id: insertion_id
      })

    children =
      Enum.map(item.children, fn child ->
        {:ok, saved_child} =
          Repo.insert(%ChecklistItem{
            position:    child.position,
            type:        child.type,
            text:        child.text,
            important:   child.important,
            appointment: child.appointment,
            core_task:   child.core_task,
            highlight:   child.highlight,
            tags:        child.tags || [],
            short_name:  child.short_name,
            parent_id:   saved.id
          })
        saved_child
      end)

    %{saved | children: children}
  end

  defp persist_insertion_item(%ChecklistItem{} = item, insertion_id) do
    {:ok, saved} =
      Repo.insert(%ChecklistItem{
        position:     item.position,
        type:         item.type,
        text:         item.text,
        important:    item.important,
        appointment:  item.appointment,
        core_task:    item.core_task,
        highlight:    item.highlight,
        tags:         item.tags || [],
        short_name:   item.short_name,
        insertion_id: insertion_id
      })

    %{saved | children: []}
  end

  defp persist_routine(%Routine{} = routine, schedule_id, tag_map) do
    {:ok, saved_routine} =
      Repo.insert(%Routine{
        position: routine.position,
        name: routine.name,
        kind: routine.kind,
        separator: routine.separator,
        daily_schedule_id: schedule_id
      })

    insert_join_tags("routine_only_tags", :routine_id, saved_routine.id, routine.only_tags, tag_map)
    insert_join_tags("routine_except_tags", :routine_id, saved_routine.id, routine.except_tags, tag_map)

    sections =
      Enum.map(routine.sections, fn section ->
        persist_section(section, saved_routine.id, tag_map)
      end)

    %{saved_routine | sections: sections}
  end

  defp persist_section(%Section{} = section, routine_id, tag_map) do
    {:ok, saved_section} =
      Repo.insert(%Section{
        position: section.position,
        type: section.type,
        name: section.name,
        routine_id: routine_id
      })

    items =
      Enum.map(section.checklist_items, fn item ->
        persist_checklist_item(item, saved_section.id, nil, tag_map)
      end)

    hints =
      Enum.map(section.hints, fn hint ->
        persist_hint(hint, saved_section.id, tag_map)
      end)

    %{saved_section | checklist_items: items, hints: hints}
  end

  defp persist_checklist_item(%ChecklistItem{} = item, section_id, parent_id, tag_map) do
    {:ok, saved} =
      Repo.insert(%ChecklistItem{
        position:    item.position,
        type:        item.type,
        text:        item.text,
        important:   item.important,
        appointment: item.appointment,
        core_task:   item.core_task,
        highlight:   item.highlight,
        slot_name:   item.slot_name,
        tags:        item.tags || [],
        short_name:  item.short_name,
        only_insert: item.only_insert || [],
        section_id:  section_id,
        parent_id:   parent_id
      })

    insert_join_tags("checklist_item_only_tags", :checklist_item_id, saved.id, item.only_tags, tag_map)
    insert_join_tags("checklist_item_except_tags", :checklist_item_id, saved.id, item.except_tags, tag_map)

    children =
      Enum.map(item.children, fn child ->
        persist_checklist_item(child, section_id, saved.id, tag_map)
      end)

    %{saved | only_tags: resolve_saved_tags(item.only_tags, tag_map),
              except_tags: resolve_saved_tags(item.except_tags, tag_map),
              children: children}
  end

  defp persist_hint(%Hint{} = hint, section_id, tag_map) do
    {:ok, saved} =
      Repo.insert(%Hint{
        position: hint.position,
        text: hint.text,
        section_id: section_id
      })

    insert_join_tags("hint_only_tags", :hint_id, saved.id, hint.only_tags, tag_map)
    insert_join_tags("hint_except_tags", :hint_id, saved.id, hint.except_tags, tag_map)

    %{saved | only_tags: resolve_saved_tags(hint.only_tags, tag_map),
              except_tags: resolve_saved_tags(hint.except_tags, tag_map)}
  end

  defp insert_join_tags(_table, _fk, _id, [], _tag_map), do: :ok

  defp insert_join_tags(table, fk_col, id, tags, tag_map) do
    rows =
      Enum.map(tags, fn tag ->
        saved_tag = tag_map[tag.name]
        %{fk_col => id, tag_id: saved_tag.id}
      end)

    Repo.insert_all(table, rows)
    :ok
  end

  defp resolve_saved_tags(tags, tag_map) do
    Enum.map(tags, fn tag -> tag_map[tag.name] end)
  end
end
