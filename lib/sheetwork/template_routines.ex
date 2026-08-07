defmodule Sheetwork.TemplateRoutines do
  @moduledoc """
  Loads the per-user routine template from the DB and adapts the routine-tasks
  into %Routine{} structs for use by Scheduling.

  Both Doc.WeeklyLoader and WeekSerializer call `load/1` when normalizing a week.
  Days that have no DailySchedule routines receive these template routines instead.
  """

  import Ecto.Query

  alias Sheetwork.Repo
  alias Sheetwork.Schema.{RoutineTemplate, Routine, SlotTrack, Task, Container}
  alias Sheetwork.TemplateRoutines.Snapshots

  @doc """
  Load the template for `user_id` and return a sorted list of `%Routine{}` structs.
  Creates an empty template lazily if none exists yet.
  Returns `[]` if the template container has no routines.
  """
  def load(user_id) do
    template = get_or_create_template(user_id)
    template = Repo.preload(template, container: [tasks: [children: [:slot_track, children: :slot_track]]])

    template.container.tasks
    |> Enum.filter(&is_nil(&1.parent_id))
    |> Enum.sort_by(& &1.order_key)
    |> Enum.with_index()
    |> Enum.map(fn {task, i} -> adapt(task, i) end)
  end

  @doc """
  Load the routine template effective on `date` for `user_id`.

  Past dates use the most recent snapshot whose `valid_from <= date`.
  If no snapshot exists for a past date, falls back to `load/1` (backward compat).
  Today and future dates always use the live template.
  """
  def load_for_date(user_id, %Date{} = date) do
    if Date.compare(date, Date.utc_today()) == :lt do
      case Snapshots.load_for_date(user_id, date) do
        nil -> load(user_id)
        routines -> routines
      end
    else
      load(user_id)
    end
  end

  @doc """
  Return all `%SlotTrack{}` records referenced by `:slot` tasks within the
  user's template routines.
  """
  def slot_tracks(user_id) do
    template = Repo.get_by(RoutineTemplate, user_id: user_id)

    case template do
      nil ->
        []

      template ->
        template = Repo.preload(template, container: [tasks: [children: [:children, :slot_track]]])

        slot_track_ids =
          template.container.tasks
          |> Enum.filter(&is_nil(&1.parent_id))
          |> Enum.flat_map(fn rt -> loaded_children(rt.children) end)
          |> Enum.flat_map(&collect_slot_track_ids/1)
          |> Enum.uniq()

        if slot_track_ids == [] do
          []
        else
          Repo.all(from st in SlotTrack, where: st.id in ^slot_track_ids)
        end
    end
  end

  @doc """
  Legacy: return slot names as strings.
  """
  def slot_names(user_id) do
    slot_tracks(user_id) |> Enum.map(& &1.name)
  end

  # ── Template bootstrap ────────────────────────────────────────────────────────

  @doc "Return the RoutineTemplate for user_id, creating an empty one lazily if it doesn't exist yet."
  def get_or_create_template(user_id) do
    case Repo.get_by(RoutineTemplate, user_id: user_id) do
      nil ->
        {:ok, container} = Repo.insert(%Container{kind: "routine_template"})
        {:ok, template} = Repo.insert(%RoutineTemplate{container_id: container.id, user_id: user_id})
        template

      template ->
        template
    end
  end

  # Adapt a Task (kind: :routine | :hint_block) into a %Routine{} struct so
  # the scheduling pipeline can work with it without changes.
  defp adapt(task, position) do
    children =
      loaded_children(task.children)
      |> Enum.sort_by(& &1.order_key)

    %Routine{
      id:          task.id,
      name:        task.text,
      kind:        task.kind,
      position:    position,
      only_tags:   task.only_tags,
      except_tags: task.except_tags,
      highlight:   task.highlight || false,
      important:   task.important || false,
      col_num:     task.col_num,
      tasks:       children
    }
  end

  defp loaded_children(list) when is_list(list), do: list
  defp loaded_children(_), do: []

  defp collect_slot_track_ids(%Task{kind: :slot, slot_track_id: id}) when not is_nil(id), do: [id]
  defp collect_slot_track_ids(%Task{kind: :item, children: children}) when is_list(children) do
    Enum.flat_map(children, &collect_slot_track_ids/1)
  end
  defp collect_slot_track_ids(_), do: []

  # ── YAML → in-memory struct (used by TemplateRoutineController) ─────────────

  @doc "Build a `%Routine{}` struct from a raw routine map entry (hint_block, separator, core_habits, or normal routine)."
  def build_daily_routine(%{"core_habits" => name} = r, tag_map) do
    tasks = build_tasks(r["items"] || [], tag_map)
    %Routine{
      position: 0,
      name: name,
      kind: :core_habits,
      only_tags: [],
      except_tags: [],
      tasks: tasks
    }
  end

  def build_daily_routine(%{"hint_block" => name} = r, _tag_map) do
    hints =
      List.wrap(r["hints"] || [])
      |> Enum.with_index(1)
      |> Enum.map(fn {item, pos} ->
        case item do
          text when is_binary(text) ->
            %Task{kind: :hint, order_key: Task.order_key(pos), text: text, only_tags: [], except_tags: []}

          %{"text" => text} = m ->
            %Task{
              kind:        :hint,
              order_key:   Task.order_key(pos),
              text:        text,
              only_tags:   List.wrap(m["only"]),
              except_tags: List.wrap(m["except"])
            }
        end
      end)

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
      tasks: [%Task{kind: :separator, order_key: Task.order_key(1), text: name, only_tags: [], except_tags: [], children: []}]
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
      col_num:    r["column"],
      tasks: tasks
    }
  end

  @doc "Build a list of `%Task{}` structs from a raw YAML items list."
  def build_tasks(items, tag_map) do
    items
    |> Enum.with_index(1)
    |> Enum.map(fn {item, pos} -> build_task(item, pos, tag_map) end)
  end

  defp build_task("---", pos, _),
    do: %Task{order_key: Task.order_key(pos), kind: :separator, only_tags: [], except_tags: [], children: []}

  defp build_task("___", pos, _),
    do: %Task{order_key: Task.order_key(pos), kind: :spacer, only_tags: [], except_tags: [], children: []}

  defp build_task(text, pos, _) when is_binary(text) or is_number(text),
    do: %Task{order_key: Task.order_key(pos), kind: :item, text: to_string(text),
              important: false, only_tags: [], except_tags: [], children: []}

  defp build_task(%{"type" => "separator"} = item, pos, _),
    do: %Task{order_key: Task.order_key(pos), kind: :separator, text: item["name"] || item["text"],
              only_tags: List.wrap(item["only"]), except_tags: List.wrap(item["except"]), children: []}

  defp build_task(%{"separator" => label} = item, pos, _),
    do: %Task{order_key: Task.order_key(pos), kind: :separator,
              text: if(label == true, do: nil, else: label),
              only_tags: List.wrap(item["only"]), except_tags: List.wrap(item["except"]), children: []}

  defp build_task(%{"text" => "---"} = item, pos, _),
    do: %Task{order_key: Task.order_key(pos), kind: :separator,
              only_tags: List.wrap(item["only"]), except_tags: List.wrap(item["except"]), children: []}

  defp build_task(%{"insert" => slot_name} = item, pos, _) when not is_map_key(item, "text"),
    do: %Task{order_key: Task.order_key(pos), kind: :slot, slot_name: slot_name,
              important: Map.get(item, "important", false),
              only_tags: List.wrap(item["only"]), except_tags: List.wrap(item["except"]), children: []}

  defp build_task(%{"text" => text, "items" => sub} = item, pos, tag_map),
    do: %Task{order_key: Task.order_key(pos), kind: :item, text: to_string(text),
              important: Map.get(item, "important", false), appointment: Map.get(item, "appointment", false),
              core_task: Map.get(item, "core_task", false), highlight: Map.get(item, "highlight", false),
              hide_when_empty: Map.get(item, "hide_when_empty", false),
              only_insert: List.wrap(Map.get(item, "only_insert", [])),
              only_tags: List.wrap(item["only"]), except_tags: List.wrap(item["except"]),
              children: build_tasks(sub, tag_map)}

  defp build_task(%{"text" => text} = item, pos, _),
    do: %Task{order_key: Task.order_key(pos), kind: :item, text: to_string(text),
              important: Map.get(item, "important", false), appointment: Map.get(item, "appointment", false),
              core_task: Map.get(item, "core_task", false), highlight: Map.get(item, "highlight", false),
              hide_when_empty: Map.get(item, "hide_when_empty", false),
              only_insert: List.wrap(Map.get(item, "only_insert", [])),
              only_tags: List.wrap(item["only"]), except_tags: List.wrap(item["except"]), children: []}

  @doc "Recursively insert a list of tasks into the database under the given container and optional parent."
  def persist_tasks(tasks, container_id, parent_id, user_id) do
    Enum.map(tasks, fn task ->
      slot_track_id = resolve_slot_track_id(task, user_id)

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
      children = persist_tasks(raw_children, container_id, saved.id, user_id)
      %{saved | children: children}
    end)
  end

  defp resolve_slot_track_id(%Task{kind: :slot, slot_name: name}, user_id) when is_binary(name) do
    Repo.one(from st in SlotTrack, where: st.name == ^name and st.user_id == ^user_id, select: st.id)
  end
  defp resolve_slot_track_id(%Task{kind: :slot, slot_track_id: id}, _user_id) when not is_nil(id), do: id
  defp resolve_slot_track_id(_task, _user_id), do: nil

  defp normalize_requires(nil), do: nil
  defp normalize_requires([]), do: nil
  defp normalize_requires(list) when is_list(list), do: Enum.join(list, " OR ")
  defp normalize_requires(str) when is_binary(str), do: str
end
