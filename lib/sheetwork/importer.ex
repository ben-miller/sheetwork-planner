defmodule Sheetwork.Importer do
  @moduledoc """
  Data map → in-memory struct tree, and optionally → DB.

  ## API

      # Build in-memory struct tree from a data map (no DB).
      {:ok, week} = Sheetwork.Importer.parse_weekly_map(data)

      # Persist a data map to DB.
      {:ok, week} = Sheetwork.Importer.import_weekly_map(data)

  Returned `%Week{}` structs contain full preloaded associations in both cases.
  DB-persisted structs additionally carry integer IDs.

  ## In-memory struct conventions

  Routines carry a virtual `tasks:` list of `%Task{}` structs (no sections).
  Week slot containers carry a virtual `tasks:` list.
  """

  alias Sheetwork.Repo
  alias Sheetwork.Schema.{
    Week, Day, DailySchedule, Routine, Container, Task,
    SlotTrack, Tag, Quote, ReflectionPrompt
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
    base = YamlElixir.read_from_file!(path)
    data = case base["base"] do
      nil -> base
      rel -> Map.merge(YamlElixir.read_from_file!(Path.join(root_dir, rel)), base)
    end
    parse_weekly_map(data)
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
  Build an in-memory `%Week{}` struct tree from a pre-merged data map.
  """
  def parse_weekly_map(data) when is_map(data) do
    {:ok, build_week_struct(data)}
  rescue
    e -> {:error, e}
  end

  @doc """
  Persist a data map as a week in the database.
  """
  def import_weekly_map(data) when is_map(data) do
    with {:ok, week} <- parse_weekly_map(data) do
      persist_week(week)
    end
  end

  # Made public for WeekFactory
  @doc "Build an in-memory `%Week{}` struct from a parsed data map (public alias for WeekFactory use)."
  def build_week_struct_from_data(data), do: build_week_struct(data)

  @doc "Persist a pre-built `%Week{}` struct to the database (public alias for WeekFactory use)."
  def persist_week_struct(week), do: persist_week(week)

  @doc "Recursively merge two maps, with `override` taking precedence at each level."
  def deep_merge_maps(base, override), do: deep_merge(base, override)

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

    # week_slot_containers are built/populated from DB slot_tracks during persist;
    # in the in-memory path they start empty.
    %Week{
      start_date: List.first(dates),
      end_date: List.last(dates),
      quote: quote,
      config: config,
      days: days,
      reflection_prompts: reflection_prompts,
      week_slot_containers: []
    }
  end

  @config_keys ~w[blanklist_width reflection_item_height week_date_range]

  defp extract_template_config(data) do
    Map.take(data, @config_keys)
  end

  defp build_day_struct(date, data, day_config, tag_map) do
    dow = Date.day_of_week(date)

    day_tag_names = compute_day_tag_names(date, day_config)
    day_tags = Enum.map(day_tag_names, &Map.fetch!(tag_map, &1))

    schedule = build_schedule(data, tag_map)

    %Day{
      date: date,
      day_of_week: dow,
      tags: day_tags,
      insertion_containers: [],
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

  # ── Schedule / routines / tasks (in-memory only — not persisted to DB) ────────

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
    acc ++ [%Routine{position: 0, name: "Core Habits", kind: :core_habits, only_tags: [], except_tags: [], tasks: tasks}]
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

  @doc "Build a `%Routine{}` struct from a raw routine map entry (hint_block, separator, or normal routine)."
  def build_daily_routine(%{"hint_block" => name} = r, _tag_map) do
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

    # Convert legacy `separator:` field to a separator task prepended to hints
    sep_tasks =
      case r["separator"] do
        s when is_binary(s) and s != "" ->
          [%Task{kind: :separator, order_key: "000000", text: s, only_tags: [], except_tags: [], children: []}]
        _ -> []
      end

    %Routine{
      position: 0,
      name: name,
      kind: :hint_block,
      only_tags: List.wrap(r["only"]),
      except_tags: List.wrap(r["except"]),
      tasks: sep_tasks ++ hints
    }
  end

  # Standalone separator entry in the routines list: `- separator: Done\n  except: [day-trip]`
  # Creates an intentional section-terminator (is_delimiter: true) that always renders
  # its tail separator, bypassing the vacuous-routine suppression that applies to normal routines.
  def build_daily_routine(%{"separator" => name} = r, _tag_map)
      when not is_map_key(r, "hint_block") and not is_map_key(r, "routine") and not is_map_key(r, "name") do
    %Routine{
      position: 0,
      name: name,
      kind: :delimiter,
      only_tags: List.wrap(r["only"] || []),
      except_tags: List.wrap(r["except"] || []),
      highlight: false,
      important: false,
      tasks: [%Task{kind: :separator, order_key: order_key(1), text: name, only_tags: [], except_tags: [], children: []}]
    }
  end

  def build_daily_routine(r, tag_map) do
    tasks = build_tasks(r["items"] || [], tag_map)

    %Routine{
      position: 0,
      name: r["routine"] || r["name"],
      kind: :routine,
      only_tags: List.wrap(r["only"]),
      except_tags: List.wrap(r["except"]),
      highlight: Map.get(r, "highlight", false) || false,
      important: Map.get(r, "important", false) || false,
      new_column: Map.get(r, "new_column", false) || false,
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

  # "___" string → :spacer (blank non-checkable vertical gap)
  defp build_task("___", pos, _tag_map) do
    %Task{order_key: order_key(pos), kind: :spacer, only_tags: [], except_tags: [], children: []}
  end

  # Plain scalar (string or number) → :item
  defp build_task(text, pos, _tag_map) when is_binary(text) or is_number(text) do
    %Task{
      order_key:   order_key(pos),
      kind:        :item,
      text:        to_string(text),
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

  # Dict with insert but no text → :slot (slot_name is virtual; resolved to slot_track_id on persist)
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
      order_key:       order_key(pos),
      kind:            :item,
      text:            to_string(text),
      important:       Map.get(item, "important", false),
      appointment:     Map.get(item, "appointment", false),
      core_task:       Map.get(item, "core_task", false),
      highlight:       Map.get(item, "highlight", false),
      hide_when_empty: Map.get(item, "hide_when_empty", false),
      only_insert:     Map.get(item, "only_insert", []) |> List.wrap(),
      only_tags:       List.wrap(item["only"]),
      except_tags:     List.wrap(item["except"]),
      children:        children
    }
  end

  # Dict with text → :item
  defp build_task(%{"text" => text} = item, pos, _tag_map) do
    %Task{
      order_key:       order_key(pos),
      kind:            :item,
      text:            to_string(text),
      important:       Map.get(item, "important", false),
      appointment:     Map.get(item, "appointment", false),
      core_task:       Map.get(item, "core_task", false),
      highlight:       Map.get(item, "highlight", false),
      hide_when_empty: Map.get(item, "hide_when_empty", false),
      only_insert:     Map.get(item, "only_insert", []) |> List.wrap(),
      only_tags:       List.wrap(item["only"]),
      except_tags:     List.wrap(item["except"]),
      children:        []
    }
  end

  # ── Helpers ──────────────────────────────────────────────────────────────────

  # Normalize requires: nil → nil, list → OR-joined string, string → string (passthrough).
  defp normalize_requires(nil), do: nil
  defp normalize_requires([]), do: nil
  defp normalize_requires(list) when is_list(list), do: Enum.join(list, " OR ")
  defp normalize_requires(str) when is_binary(str), do: str

  # Lexicographic order key from 1-based position integer.
  # Zero-padded 6-digit decimal string: pos 1 → "000001", pos 99 → "000099".
  # Always lexicographically sortable. Sufficient for any realistic list size.
  @doc "Convert a 1-based position integer to a zero-padded 6-digit lexicographic order key string."
  def order_key(pos) when is_integer(pos) and pos >= 1 do
    String.pad_leading(Integer.to_string(pos), 6, "0")
  end

  defp title_case(slug) do
    slug
    |> String.split("-")
    |> Enum.map_join(" ", &String.capitalize/1)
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
        # day_tags are UI-owned — never deleted on re-import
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
    |> Ecto.Multi.run(:week_slot_containers, fn _repo, %{week: saved_week} ->
      containers = persist_week_slot_containers(saved_week.id)
      {:ok, containers}
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{week: saved_week, quote: saved_quote, reflection_prompts: prompts, days: days, week_slot_containers: wsc}} ->
        {:ok, %{saved_week | quote: saved_quote, reflection_prompts: prompts, days: days, week_slot_containers: wsc}}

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

  # Ensure containers exist for all week-scoped slot_tracks.
  defp persist_week_slot_containers(week_id) do
    week_tracks = Repo.all(from st in SlotTrack, where: st.scope == "week", order_by: st.name)

    Enum.with_index(week_tracks, 1) |> Enum.map(fn {track, pos} ->
      case Repo.one(
        from c in Container,
          where: c.kind == "week_slot" and c.slot_track_id == ^track.id and c.week_id == ^week_id
      ) do
        %Container{} = existing -> existing
        nil ->
          {:ok, container} = Repo.insert(%Container{
            kind: "week_slot",
            slot_track_id: track.id,
            week_id: week_id,
            position: pos
          })
          container
      end
    end)
  end

  defp persist_day(%Day{} = day, week_id, tag_map) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    existing_day = Repo.get_by(Day, date: day.date)

    saved_day =
      if is_nil(existing_day) do
        # Brand new day: create its day_tags container and seed default tags
        {:ok, day_tags_container} = Repo.insert(%Container{kind: "day_tags"})

        {_, [inserted]} =
          Repo.insert_all(
            Day,
            [%{date: day.date, day_of_week: day.day_of_week, week_id: week_id,
               day_tags_container_id: day_tags_container.id, inserted_at: now, updated_at: now}],
            returning: true
          )

        day_tag_rows = Enum.map(day.tags, fn tag ->
          %{day_id: inserted.id, tag_id: tag_map[tag.name].id}
        end)
        if day_tag_rows != [], do: Repo.insert_all("day_tags", day_tag_rows)

        inserted
      else
        # Existing day: update only YAML-owned fields, leave day_tags untouched
        {:ok, updated} =
          Repo.update(Ecto.Changeset.change(existing_day,
            week_id: week_id, day_of_week: day.day_of_week, updated_at: now))
        updated
      end

    # Ensure insertion containers exist for every day-scoped slot_track in the DB.
    day_tracks = Repo.all(from st in SlotTrack, where: st.scope == "day")
    Enum.each(day_tracks, fn track ->
      persist_insertion_container(track.id, saved_day.id)
    end)

    saved_day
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

  defp persist_insertion_container(slot_track_id, day_id) do
    case Repo.one(
      from c in Container,
        where: c.kind == "insertion" and c.slot_track_id == ^slot_track_id and c.day_id == ^day_id
    ) do
      %Container{} = existing -> existing
      nil ->
        {:ok, container} = Repo.insert(%Container{
          kind: "insertion",
          slot_track_id: slot_track_id,
          day_id: day_id
        })
        container
    end
  end

  # Insert tasks recursively. Children share the same container_id, get parent_id set.
  # For :slot tasks, resolves slot_name (virtual) → slot_track_id (DB FK) via upsert.
  @doc "Recursively insert a list of tasks into the database under the given container and optional parent."
  def persist_tasks(tasks, container_id, parent_id) do
    Enum.map(tasks, fn task ->
      slot_track_id = resolve_slot_track_id(task)

      {:ok, saved} =
        Repo.insert(%Task{
          kind:            task.kind,
          text:            task.text,
          order_key:       task.order_key,
          important:       task.important || false,
          appointment:     task.appointment || false,
          core_task:       task.core_task || false,
          highlight:       task.highlight || false,
          hide_when_empty: task.hide_when_empty || false,
          slot_track_id:   slot_track_id,
          satisfies:     task.satisfies || [],
          applies:       task.applies || [],
          requires:      normalize_requires(task.requires),
          prefers:       task.prefers || [],
          short_name:    task.short_name,
          only_insert:   task.only_insert || [],
          only_tags:     task.only_tags || [],
          except_tags:   task.except_tags || [],
          container_id:  container_id,
          parent_id:     parent_id
        })

      raw_children = case task.children do
        list when is_list(list) -> list
        _ -> []
      end
      children = persist_tasks(raw_children, container_id, saved.id)
      %{saved | children: children}
    end)
  end

  # Resolve slot_name (virtual string) to a slot_track_id.
  # The slot track must already exist — callers are responsible for validating this upfront.
  defp resolve_slot_track_id(%Task{kind: :slot, slot_name: name}) when is_binary(name) do
    Repo.one(from st in SlotTrack, where: st.name == ^name, select: st.id)
  end

  defp resolve_slot_track_id(%Task{kind: :slot, slot_track_id: id}) when not is_nil(id), do: id
  defp resolve_slot_track_id(_task), do: nil

  # When a new slot_track is encountered, create insertion containers for all existing days.
  # Public so ConfigController can call it after upserting slot tracks via the admin UI.
  @doc "Ensure every existing day has an insertion container for the given slot track, creating any that are missing."
  def ensure_insertion_containers_for_track(slot_track_id) do
    all_day_ids = Repo.all(from d in Day, select: d.id)

    existing_day_ids =
      Repo.all(
        from c in Container,
          where: c.kind == "insertion" and c.slot_track_id == ^slot_track_id,
          select: c.day_id
      )
      |> MapSet.new()

    now = DateTime.utc_now() |> DateTime.truncate(:second)

    missing_rows =
      Enum.reject(all_day_ids, &MapSet.member?(existing_day_ids, &1))
      |> Enum.map(fn day_id ->
        %{kind: "insertion", slot_track_id: slot_track_id, day_id: day_id,
          inserted_at: now, updated_at: now}
      end)

    if missing_rows != [] do
      Repo.insert_all(Container, missing_rows)
    end
  end
end
