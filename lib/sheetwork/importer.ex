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

  ## In-memory struct conventions

  Routines carry a virtual `tasks:` list of `%Task{}` structs (no sections).
  Insertions carry a virtual `tasks:` list.
  WeekSlots carry a virtual `tasks:` list.
  """

  alias Sheetwork.Repo
  alias Sheetwork.Schema.{
    Week, Day, DailySchedule, Routine, Container, Task,
    Insertion, Tag, Quote, ReflectionPrompt, WeekSlot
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

  @doc """
  Import a pre-merged data map into the database.

  Like `import_weekly/2` but accepts a map instead of a file path.
  Useful for tests.
  """
  def import_weekly_map(data) when is_map(data) do
    with {:ok, week} <- parse_weekly_map(data) do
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
        slots_path = Path.join(Path.dirname(base_path), "slots.yml")
        base_data =
          if File.exists?(slots_path) do
            deep_merge(base_data, YamlElixir.read_from_file!(slots_path))
          else
            base_data
          end
        deep_merge(base_data, data)
    end
  end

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
    day_config = data["days"] || %{}

    tag_map = collect_all_tags(data, dates, day_config)

    config = extract_template_config(data)

    days =
      Enum.map(dates, fn date ->
        build_day_struct(date, data, day_config, tag_map)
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

  @config_keys ~w[blanklist_width reflection_item_height week_date_range]

  defp extract_template_config(data) do
    base = Map.take(data, @config_keys)
    slot_types = data["slot_targets"] || %{}
    base = if slot_types == %{}, do: base, else: Map.put(base, "slot_targets", slot_types)
    slot_registry = data["slot_registry"] || %{}
    if slot_registry == %{}, do: base, else: Map.put(base, "slot_registry", slot_registry)
  end

  # ── Week slots ───────────────────────────────────────────────────────────────

  defp build_week_slots(data) do
    slot_types = data["slot_targets"] || %{}

    slot_types
    |> Enum.filter(fn {_name, cfg} -> Map.get(cfg, "scope") == "week" end)
    |> Enum.with_index(1)
    |> Enum.map(fn {{slot_type, _cfg}, pos} ->
      items = data[slot_type] |> List.wrap()
      build_week_slot(slot_type, items, pos)
    end)
  end

  defp build_week_slot(slot_type, items, position) do
    tasks =
      items
      |> Enum.with_index(1)
      |> Enum.map(fn {item, pos} ->
        case item do
          text when is_binary(text) ->
            %Task{kind: :item, order_key: order_key(pos), text: text, tags: [], short_name: nil}

          %{} = m ->
            text = m["text"] || m["name"]
            tags = parse_tag_names(Map.get(m, "tags"))
            short = m["short"] || List.first(tags)
            %Task{kind: :item, order_key: order_key(pos), text: text, short_name: short, tags: tags,
                  requires: List.wrap(m["requires"]), prefers: List.wrap(m["prefers"])}
        end
      end)

    %WeekSlot{slot_type: slot_type, position: position, tasks: tasks}
  end

  defp build_day_struct(date, data, day_config, tag_map) do
    dow = Date.day_of_week(date)
    abbrev = Enum.at(@day_abbrevs, dow - 1)

    day_tag_names = compute_day_tag_names(date, day_config)
    day_tags = Enum.map(day_tag_names, &Map.fetch!(tag_map, &1))

    insertions = build_insertions(abbrev, day_config)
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

  defp collect_all_tags(_data, dates, day_config) do
    names =
      []
      |> add_auto_tags(dates)
      |> add_day_custom_tags(day_config)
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

  defp add_day_custom_tags(acc, day_config) do
    custom =
      Enum.flat_map(day_config, fn {_abbrev, val} ->
        case val do
          %{"tags" => tags} -> List.wrap(tags)
          list when is_list(list) -> list
          str when is_binary(str) -> [str]
          _ -> []
        end
      end)

    acc ++ custom
  end

  # ── Day tag computation ──────────────────────────────────────────────────────

  defp compute_day_tag_names(%Date{} = date, day_config) do
    dow = Date.day_of_week(date)
    abbrev = Enum.at(@day_abbrevs, dow - 1)
    is_weekend = dow >= 6

    base = [abbrev, if(is_weekend, do: "weekend", else: "weekday")]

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

  # ── Insertions ───────────────────────────────────────────────────────────────

  defp build_insertions(abbrev, day_config) do
    entry = Map.get(day_config, abbrev, [])

    case entry do
      %{"insertions" => insertions} when is_list(insertions) ->
        insertions
        |> Enum.with_index(1)
        |> Enum.map(fn {ins, _pos} ->
          name = ins["insertion"]
          build_insertion(name, Map.delete(ins, "insertion"))
        end)

      _ ->
        []
    end
  end

  defp build_insertion(name, val) do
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

    tasks =
      items
      |> Enum.with_index(1)
      |> Enum.map(fn {item, pos} ->
        item = if is_map(item) and not Map.has_key?(item, "text") and Map.has_key?(item, "name"),
          do: Map.put(item, "text", item["name"]),
          else: item
        build_insertion_task(item, pos)
      end)

    %Insertion{name: name, display_name: display_name, tasks: tasks}
  end

  defp build_insertion_task(text, pos) when is_binary(text) do
    %Task{kind: :item, order_key: order_key(pos), text: text,
          tags: [], only_tags: [], except_tags: [], children: []}
  end

  defp build_insertion_task(%{"text" => text, "items" => sub_items} = m, pos) do
    children =
      sub_items
      |> Enum.with_index(1)
      |> Enum.map(fn
        {s, p} when is_binary(s) ->
          %Task{kind: :item, order_key: order_key(p), text: s, tags: [], only_tags: [], except_tags: [], children: []}
        {sm, p} when is_map(sm) ->
          t = sm["text"] || sm["name"]
          %Task{
            kind: :item, order_key: order_key(p), text: t,
            important: Map.get(sm, "important", false), appointment: Map.get(sm, "appointment", false),
            core_task: Map.get(sm, "core_task", false), highlight: Map.get(sm, "highlight", false),
            tags: parse_tag_names(Map.get(sm, "tags")), short_name: sm["short"],
            only_tags: [], except_tags: [], children: []
          }
      end)

    %Task{
      kind: :item, order_key: order_key(pos), text: text,
      important: Map.get(m, "important", false), appointment: Map.get(m, "appointment", false),
      core_task: Map.get(m, "core_task", false), highlight: Map.get(m, "highlight", false),
      tags: parse_tag_names(Map.get(m, "tags")), requires: List.wrap(m["requires"]),
      prefers: List.wrap(m["prefers"]), short_name: m["short"],
      only_tags: [], except_tags: [], children: children
    }
  end

  defp build_insertion_task(%{"text" => text} = m, pos) do
    %Task{
      kind: :item, order_key: order_key(pos), text: text,
      important: Map.get(m, "important", false), appointment: Map.get(m, "appointment", false),
      core_task: Map.get(m, "core_task", false), highlight: Map.get(m, "highlight", false),
      tags: parse_tag_names(Map.get(m, "tags")), requires: List.wrap(m["requires"]),
      prefers: List.wrap(m["prefers"]), short_name: m["short"],
      only_tags: [], except_tags: [], children: []
    }
  end

  # ── Schedule / routines / tasks ───────────────────────────────────────────────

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
    tasks = build_tasks(items, tag_map)
    acc ++ [%Routine{position: 0, name: "Core Habits", kind: :routine, only_tags: [], except_tags: [], tasks: tasks}]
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

  defp build_daily_routine(%{"hint_block" => name} = r, _tag_map) do
    hints =
      List.wrap(r["hints"] || [])
      |> Enum.with_index(1)
      |> Enum.map(fn {item, pos} ->
        case item do
          text when is_binary(text) ->
            %Task{kind: :hint, order_key: order_key(pos), text: text, only_tags: [], except_tags: []}

          %{"text" => text} = m ->
            %Task{
              kind:        :hint,
              order_key:   order_key(pos),
              text:        text,
              only_tags:   List.wrap(m["only"]),
              except_tags: List.wrap(m["except"])
            }
        end
      end)

    %Routine{
      position: 0,
      name: name,
      kind: :hint_block,
      separator: r["separator"],
      only_tags: List.wrap(r["only"]),
      except_tags: List.wrap(r["except"]),
      tasks: hints
    }
  end

  defp build_daily_routine(r, tag_map) do
    tasks = build_tasks(r["items"] || [], tag_map)

    %Routine{
      position: 0,
      name: r["routine"] || r["name"],
      kind: :routine,
      separator: nil,
      only_tags: List.wrap(r["only"]),
      except_tags: List.wrap(r["except"]),
      tasks: tasks
    }
  end

  defp build_reflection_prompts(items, _tag_map) do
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
            only_tags: List.wrap(m["only"]),
            except_tags: List.wrap(m["except"])
          }
      end
    end)
  end

  # ── Task building ─────────────────────────────────────────────────────────────

  defp build_tasks(items, tag_map) do
    items
    |> Enum.with_index(1)
    |> Enum.map(fn {item, pos} -> build_task(item, pos, tag_map) end)
  end

  # "---" string → anonymous :separator
  defp build_task("---", pos, _tag_map) do
    %Task{order_key: order_key(pos), kind: :separator, only_tags: [], except_tags: [], children: []}
  end

  # Plain string → :item
  defp build_task(text, pos, _tag_map) when is_binary(text) do
    %Task{
      order_key:   order_key(pos),
      kind:        :item,
      text:        text,
      important:   false,
      only_tags:   [],
      except_tags: [],
      children:    []
    }
  end

  # Dict with type: separator → named :separator
  defp build_task(%{"type" => "separator"} = item, pos, _tag_map) do
    label = item["name"] || item["text"]
    %Task{
      order_key:   order_key(pos),
      kind:        :separator,
      text:        label,
      only_tags:   List.wrap(item["only"]),
      except_tags: List.wrap(item["except"]),
      children:    []
    }
  end

  # Dict with separator key → named :separator
  defp build_task(%{"separator" => label} = item, pos, _tag_map) do
    %Task{
      order_key:   order_key(pos),
      kind:        :separator,
      text:        if(label == true, do: nil, else: label),
      only_tags:   List.wrap(item["only"]),
      except_tags: List.wrap(item["except"]),
      children:    []
    }
  end

  # Dict with text "---" → anonymous :separator
  defp build_task(%{"text" => "---"} = item, pos, _tag_map) do
    %Task{
      order_key:   order_key(pos),
      kind:        :separator,
      only_tags:   List.wrap(item["only"]),
      except_tags: List.wrap(item["except"]),
      children:    []
    }
  end

  # Dict with insert but no text → :slot
  defp build_task(%{"insert" => slot_name} = item, pos, _tag_map)
       when not is_map_key(item, "text") do
    %Task{
      order_key:   order_key(pos),
      kind:        :slot,
      slot_name:   slot_name,
      important:   Map.get(item, "important", false),
      only_tags:   List.wrap(item["only"]),
      except_tags: List.wrap(item["except"]),
      children:    []
    }
  end

  # Dict with text + sub-items → :item with children
  defp build_task(%{"text" => text, "items" => sub_items} = item, pos, tag_map) do
    children = build_tasks(sub_items, tag_map)

    %Task{
      order_key:   order_key(pos),
      kind:        :item,
      text:        text,
      important:   Map.get(item, "important", false),
      appointment: Map.get(item, "appointment", false),
      core_task:   Map.get(item, "core_task", false),
      highlight:   Map.get(item, "highlight", false),
      only_insert: Map.get(item, "only_insert", []) |> List.wrap(),
      only_tags:   List.wrap(item["only"]),
      except_tags: List.wrap(item["except"]),
      children:    children
    }
  end

  # Dict with text → :item
  defp build_task(%{"text" => text} = item, pos, _tag_map) do
    %Task{
      order_key:   order_key(pos),
      kind:        :item,
      text:        text,
      important:   Map.get(item, "important", false),
      appointment: Map.get(item, "appointment", false),
      core_task:   Map.get(item, "core_task", false),
      highlight:   Map.get(item, "highlight", false),
      only_insert: Map.get(item, "only_insert", []) |> List.wrap(),
      only_tags:   List.wrap(item["only"]),
      except_tags: List.wrap(item["except"]),
      children:    []
    }
  end

  # ── Helpers ──────────────────────────────────────────────────────────────────

  # Tags are stored as plain string arrays (not %{"name" => tag} maps).
  defp parse_tag_names(nil), do: []
  defp parse_tag_names([]), do: []
  defp parse_tag_names(tags) when is_list(tags) do
    Enum.map(tags, fn
      t when is_binary(t) -> t
      %{"name" => name} -> name
    end)
  end

  # Lexicographic order key from 1-based position integer.
  # Zero-padded 6-digit decimal string: pos 1 → "000001", pos 99 → "000099".
  # Always lexicographically sortable. Sufficient for any realistic list size.
  def order_key(pos) when is_integer(pos) and pos >= 1 do
    String.pad_leading(Integer.to_string(pos), 6, "0")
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

  defp collect_routine_slot_names(routine) do
    (routine.tasks || [])
    |> Enum.flat_map(fn
      %{kind: :slot, slot_name: name} when is_binary(name) -> [name]
      _ -> []
    end)
  end

  # ── DB persistence ───────────────────────────────────────────────────────────

  defp persist_week(%Week{} = week) do
    dates = Enum.map(week.days, & &1.date)
    lock_key = :erlang.phash2(Date.to_iso8601(week.start_date))

    Ecto.Multi.new()
    |> Ecto.Multi.run(:lock, fn repo, _changes ->
      Ecto.Adapters.SQL.query!(repo, "SELECT pg_advisory_xact_lock($1)", [lock_key])
      {:ok, :locked}
    end)
    |> Ecto.Multi.run(:delete_yaml_owned, fn repo, _changes ->
      # Find existing day IDs for these dates
      day_ids = repo.all(from d in Day, where: d.date in ^dates, select: d.id)

      if day_ids != [] do
        # Delete routine containers → cascades to routines + their tasks
        routine_container_ids =
          repo.all(
            from r in Routine,
              join: ds in DailySchedule, on: r.daily_schedule_id == ds.id,
              where: ds.day_id in ^day_ids,
              select: r.container_id
          )

        if routine_container_ids != [] do
          repo.delete_all(from c in Container, where: c.id in ^routine_container_ids)
        end

        repo.delete_all(from ds in DailySchedule, where: ds.day_id in ^day_ids)
        repo.delete_all(from dt in "day_tags", where: dt.day_id in ^day_ids)
      end

      # Delete week-level YAML-owned data (quote, reflection_prompts)
      existing_week = repo.one(from w in Week, where: w.start_date == ^week.start_date)

      if existing_week do
        repo.delete_all(from q in Quote, where: q.week_id == ^existing_week.id)
        repo.delete_all(from rp in ReflectionPrompt, where: rp.week_id == ^existing_week.id)
      end

      {:ok, :ok}
    end)
    |> Ecto.Multi.run(:tags, fn _repo, _changes ->
      upsert_tags(collect_tag_structs(week))
    end)
    |> Ecto.Multi.run(:week, fn _repo, _changes ->
      now = DateTime.utc_now() |> DateTime.truncate(:second)
      attrs = %{start_date: week.start_date, end_date: week.end_date, config: week.config, inserted_at: now, updated_at: now}
      {_, [saved]} = Repo.insert_all(Week, [attrs],
        on_conflict: {:replace, [:end_date, :config, :updated_at]},
        conflict_target: [:start_date],
        returning: true
      )
      {:ok, saved}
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

  defp collect_tag_structs(%Week{days: days}) do
    Enum.flat_map(days, & &1.tags)
  end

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
    case Repo.get_by(WeekSlot, week_id: week_id, slot_type: slot.slot_type) do
      %WeekSlot{} = existing ->
        existing

      nil ->
        {:ok, container} = Repo.insert(%Container{kind: "week_slot", name: slot.slot_type})

        {:ok, saved_slot} =
          Repo.insert(%WeekSlot{
            week_id:      week_id,
            slot_type:    slot.slot_type,
            position:     slot.position,
            container_id: container.id
          })

        saved_slot
    end
  end

  defp persist_day(%Day{} = day, week_id, tag_map) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    {_, [saved_day]} = Repo.insert_all(Day, [%{date: day.date, day_of_week: day.day_of_week, week_id: week_id, inserted_at: now, updated_at: now}],
      on_conflict: {:replace, [:week_id, :day_of_week, :updated_at]},
      conflict_target: [:date],
      returning: true
    )

    day_tag_rows =
      Enum.map(day.tags, fn tag ->
        %{day_id: saved_day.id, tag_id: tag_map[tag.name].id}
      end)

    Repo.insert_all("day_tags", day_tag_rows)

    insertions =
      Enum.map(day.insertions, fn ins ->
        persist_insertion(ins, saved_day.id)
      end)

    {:ok, saved_schedule} = Repo.insert(%DailySchedule{day_id: saved_day.id})

    routines =
      Enum.map(day.schedule.routines, fn routine ->
        persist_routine(routine, saved_schedule.id)
      end)

    # Ensure insertion records exist for every slot referenced in the routines.
    # A routine may have {:slot, slot_name} tasks that reference insertion names
    # which aren't explicitly listed in the YAML day config — those need empty
    # insertion containers so the UI can accept dropped tasks.
    slot_names = routines |> Enum.flat_map(&collect_routine_slot_names/1) |> Enum.uniq()
    Enum.each(slot_names, fn name ->
      persist_insertion(%Insertion{name: name, display_name: nil, tasks: []}, saved_day.id)
    end)

    %{
      saved_day
      | insertions: insertions,
        schedule: %{saved_schedule | routines: routines}
    }
  end

  defp persist_reflection_prompt(%ReflectionPrompt{} = prompt, week_id, _tag_map) do
    {:ok, saved} =
      Repo.insert(%ReflectionPrompt{
        position:    prompt.position,
        text:        prompt.text,
        only_tags:   prompt.only_tags,
        except_tags: prompt.except_tags,
        week_id:     week_id
      })

    saved
  end

  defp persist_insertion(%Insertion{} = ins, day_id) do
    case Repo.get_by(Insertion, day_id: day_id, name: ins.name) do
      %Insertion{} = existing ->
        existing

      nil ->
        {:ok, container} = Repo.insert(%Container{kind: "insertion", name: ins.name})

        {:ok, saved_ins} =
          Repo.insert(%Insertion{
            name:         ins.name,
            display_name: ins.display_name,
            day_id:       day_id,
            container_id: container.id
          })

        saved_ins
    end
  end

  defp persist_routine(%Routine{} = routine, schedule_id) do
    {:ok, container} = Repo.insert(%Container{kind: "routine", name: routine.name})

    {:ok, saved_routine} =
      Repo.insert(%Routine{
        position:          routine.position,
        name:              routine.name,
        kind:              routine.kind,
        separator:         routine.separator,
        only_tags:         routine.only_tags,
        except_tags:       routine.except_tags,
        daily_schedule_id: schedule_id,
        container_id:      container.id
      })

    tasks = persist_tasks(routine.tasks || [], container.id, nil)

    %{saved_routine | tasks: tasks}
  end

  # Insert tasks recursively. Children share the same container_id, get parent_id set.
  defp persist_tasks(tasks, container_id, parent_id) do
    Enum.map(tasks, fn task ->
      {:ok, saved} =
        Repo.insert(%Task{
          kind:         task.kind,
          text:         task.text,
          order_key:    task.order_key,
          important:    task.important || false,
          appointment:  task.appointment || false,
          core_task:    task.core_task || false,
          highlight:    task.highlight || false,
          slot_name:    task.slot_name,
          tags:         task.tags || [],
          requires:     task.requires || [],
          prefers:      task.prefers || [],
          short_name:   task.short_name,
          only_insert:  task.only_insert || [],
          only_tags:    task.only_tags || [],
          except_tags:  task.except_tags || [],
          container_id: container_id,
          parent_id:    parent_id
        })

      raw_children = case task.children do
        list when is_list(list) -> list
        _ -> []
      end
      children = persist_tasks(raw_children, container_id, saved.id)
      %{saved | children: children}
    end)
  end
end
