defmodule SheetworkWeb.Api.TemplateRoutineController do
  use SheetworkWeb, :controller

  import Ecto.Query
  require Logger

  alias Sheetwork.{Repo, TemplateRoutines}
  alias Sheetwork.Schema.{RoutineTemplate, Task, SlotTrack}
  alias Sheetwork.TemplateRoutines.{YamlCodec, Snapshots}

  defp broadcast_template_changed do
    Phoenix.PubSub.broadcast(Sheetwork.PubSub, "worksheets:changed", %{path: "template"})
  end

  # GET /api/template
  # Returns all root routine tasks with yaml blob + item preview, plus the
  # whole structure as one combined YAML document (structure_yaml) for the
  # bulk editor.
  def index(conn, _params) do
    user_id = conn.assigns.current_scope.user.id

    case load_template(user_id) do
      nil ->
        json(conn, %{routines: [], core_task: nil, structure_yaml: ""})

      {_template, container_id, root_tasks, core_habits_task} ->
        routines = Enum.map(root_tasks, &serialize_routine(&1, container_id))
        core_task = core_habits_task && serialize_core_habits_routine(core_habits_task)
        json(conn, %{routines: routines, core_task: core_task, structure_yaml: build_structure_yaml(root_tasks)})
    end
  end

  # PUT /api/template
  # Payload: %{"yaml" => "..."} — a top-level YAML list of routine/hint_block/
  # separator blocks (the same per-item shape as the single-routine editor,
  # just combined). Diffs against the current structure by name: entries
  # matching an existing routine/hint_block name are updated in place
  # (same task id, so snapshot history is preserved); unmatched entries are
  # created; existing routines/hint_blocks absent from the document are
  # deleted. Separators have no stable name to match on, so they're always
  # replaced wholesale. core_habits isn't managed here — edit it via its own
  # card, same as before.
  def update_structure(conn, %{"yaml" => yaml}) do
    user_id = conn.assigns.current_scope.user.id

    with {:ok, list} <- YamlCodec.parse_list(yaml),
         :ok <- validate_structure_list(list),
         :ok <- validate_slot_names_list(list, user_id),
         {:ok, _} <- apply_structure(user_id, list) do
      case load_template(user_id) do
        nil ->
          json(conn, %{routines: [], core_task: nil, structure_yaml: ""})

        {_template, container_id, root_tasks, core_habits_task} ->
          routines = Enum.map(root_tasks, &serialize_routine(&1, container_id))
          core_task = core_habits_task && serialize_core_habits_routine(core_habits_task)
          json(conn, %{routines: routines, core_task: core_task, structure_yaml: build_structure_yaml(root_tasks)})
      end
    else
      {:error, %YamlElixir.ParsingError{} = e} ->
        conn |> put_status(422) |> json(%{error: "Invalid YAML: #{Exception.message(e)}"})

      {:error, reason} when is_binary(reason) ->
        conn |> put_status(422) |> json(%{error: reason})

      {:error, reason} ->
        server_error(conn, "update_structure", reason)
    end
  end

  # DELETE /api/template/routines/:id
  def delete(conn, %{"id" => id_str}) do
    user_id = conn.assigns.current_scope.user.id

    with {:ok, task} <- fetch_template_task(user_id, id_str),
         {:ok, _} <- delete_routine_task(task) do
      Snapshots.upsert_today_snapshot(user_id)
      Sheetwork.PdfWorker.rerender_and_notify(user_id)
      broadcast_template_changed()
      json(conn, %{ok: true})
    else
      {:error, :not_found} ->
        conn |> put_status(404) |> json(%{error: "Routine not found"})
      {:error, :not_in_template} ->
        conn |> put_status(403) |> json(%{error: "Task is not in the routine template"})
      {:error, reason} -> server_error(conn, "delete", reason)
    end
  end

  # PUT /api/template/routines/:id
  # Payload: %{"yaml" => "..."}
  def update(conn, %{"id" => id_str, "yaml" => yaml}) do
    user_id = conn.assigns.current_scope.user.id
    Logger.debug("[TemplateRoutineController] update id=#{id_str} yaml=#{inspect(yaml)}")

    with {:ok, task} <- fetch_template_task(user_id, id_str),
         {:ok, map} <- YamlCodec.parse(yaml),
         :ok <- validate_structure(map),
         :ok <- validate_slot_names(map, user_id),
         routine <- TemplateRoutines.build_daily_routine(normalize_routine_map(map), %{}),
         {:ok, updated_task} <- apply_routine_update(task, routine, user_id) do
      updated_task = Repo.preload(updated_task, [children: [:slot_track, children: :slot_track]], force: true)
      container_id = updated_task.container_id
      Snapshots.upsert_today_snapshot(user_id)
      Sheetwork.PdfWorker.rerender_and_notify(user_id)
      broadcast_template_changed()
      serialized =
        if updated_task.kind == :core_habits do
          serialize_core_habits_routine(updated_task)
        else
          serialize_routine(updated_task, container_id)
        end
      json(conn, serialized)
    else
      {:error, :not_found} ->
        conn |> put_status(404) |> json(%{error: "Routine not found"})

      {:error, :not_in_template} ->
        conn |> put_status(403) |> json(%{error: "Task is not in the routine template"})

      {:error, %YamlElixir.ParsingError{} = e} ->
        conn |> put_status(422) |> json(%{error: "Invalid YAML: #{Exception.message(e)}"})

      {:error, reason} when is_binary(reason) ->
        conn |> put_status(422) |> json(%{error: reason})

      {:error, reason} -> server_error(conn, "update", reason)
    end
  end


  # GET /api/template/snapshots?dates[]=2026-03-18&dates[]=2026-03-19
  def snapshots(conn, %{"dates" => dates}) when is_list(dates) do
    user_id = conn.assigns.current_scope.user.id

    result = Map.new(dates, fn date_str ->
      date = Date.from_iso8601!(date_str)
      routines =
        TemplateRoutines.load_for_date(user_id, date)
        |> Enum.reject(&(&1.kind == :core_habits))
      serialized = Enum.map(routines, &serialize_routine_from_struct/1)
      {date_str, serialized}
    end)
    json(conn, result)
  end

  def snapshots(conn, _params) do
    json(conn, %{})
  end

  # ── Helpers ──────────────────────────────────────────────────────────────

  defp server_error(conn, op, reason) do
    Logger.error("[TemplateRoutineController] #{op} failed: #{inspect(reason)}")
    conn |> put_status(500) |> json(%{error: "Internal error"})
  end

  defp load_template(user_id) do
    case Repo.get_by(RoutineTemplate, user_id: user_id) do
      nil ->
        nil

      template ->
        template = Repo.preload(template, container: [tasks: [children: [:slot_track, children: :slot_track]]])
        container_id = template.container_id

        all_roots =
          template.container.tasks
          |> Enum.filter(&is_nil(&1.parent_id))

        core_habits_task = Enum.find(all_roots, &(&1.kind == :core_habits))

        root_tasks =
          all_roots
          |> Enum.reject(&(&1.kind == :core_habits))
          |> Enum.sort_by(& &1.order_key)

        {template, container_id, root_tasks, core_habits_task}
    end
  end

  defp fetch_template_task(user_id, id_str) do
    id = String.to_integer(id_str)

    case Repo.get(Task, id) do
      nil ->
        {:error, :not_found}

      task ->
        case Repo.get_by(RoutineTemplate, user_id: user_id) do
          nil ->
            {:error, :not_in_template}

          template ->
            if task.container_id == template.container_id do
              {:ok, task}
            else
              {:error, :not_in_template}
            end
        end
    end
  end

  defp validate_structure_list(list) do
    Enum.reduce_while(list, :ok, fn map, :ok ->
      cond do
        Map.has_key?(map, "core_habits") ->
          {:halt, {:error, "core_habits can't be edited here — use the Core Habits card"}}

        true ->
          case validate_structure(map) do
            :ok -> {:cont, :ok}
            error -> {:halt, error}
          end
      end
    end)
  end

  defp validate_slot_names_list(list, user_id) do
    Enum.reduce_while(list, :ok, fn map, :ok ->
      case validate_slot_names(map, user_id) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  defp build_structure_yaml(root_tasks) do
    root_tasks
    |> Enum.map(&YamlCodec.serialize_list_item/1)
    |> Enum.join("\n")
  end

  # Diffs `list` (parsed routine/hint_block/separator maps, in document
  # order) against the current template and applies create/update/delete so
  # the DB matches. Matched by name for routine/hint_block (preserves task
  # id + snapshot history across edits); separators are always replaced
  # wholesale since they have no reliable identity to match on.
  defp apply_structure(user_id, list) do
    template = TemplateRoutines.get_or_create_template(user_id)
    container_id = template.container_id

    Repo.transaction(fn ->
      existing =
        Repo.all(
          from t in Task,
            where: t.container_id == ^container_id and is_nil(t.parent_id) and t.kind != :core_habits
        )

      # Grouped (not a flat map) because routine names aren't guaranteed
      # unique in practice — real data has duplicates (e.g. two routines
      # both named "Get Ready"). Each occurrence in the document matches
      # the next unclaimed existing task with that name, in order, so
      # duplicates round-trip correctly instead of collapsing to one.
      existing_by_name =
        existing
        |> Enum.reject(&(&1.kind == :delimiter))
        |> Enum.group_by(& &1.text)

      existing
      |> Enum.filter(&(&1.kind == :delimiter))
      |> Enum.each(&delete_routine_task/1)

      # (container_id, order_key) is unique among *all* root tasks,
      # including core_habits — excluded from `existing`/matching above
      # since it isn't part of the reorderable set, but it still occupies a
      # slot in that same order_key namespace and must be moved out of the
      # way too, or the new document's first entries can collide with
      # whatever key it already happens to hold.
      core_habits_task =
        Repo.one(
          from t in Task,
            where: t.container_id == ^container_id and is_nil(t.parent_id) and t.kind == :core_habits
        )

      # Reassigning final order_keys one row at a time, in document order,
      # would transiently collide with whatever row currently holds that
      # key whenever the save actually changes the order (e.g. two routines
      # swapping position). Bumping everything to a guaranteed-unique
      # temporary key first avoids that.
      to_bump = if core_habits_task, do: [core_habits_task | existing], else: existing

      to_bump
      |> Enum.reject(&(&1.kind == :delimiter))
      |> Enum.each(fn task ->
        Repo.update!(Ecto.Changeset.change(task, order_key: "tmp-#{task.id}"))
      end)

      remaining_by_name =
        list
        |> Enum.with_index(1)
        |> Enum.reduce(existing_by_name, fn {map, i}, remaining ->
          routine = TemplateRoutines.build_daily_routine(normalize_routine_map(map), %{})
          order_key = Task.order_key(i)

          case routine.kind do
            :delimiter ->
              create_root_task(routine, container_id, order_key, user_id)
              remaining

            _ ->
              case Map.get(remaining, routine.name, []) do
                [task | rest] ->
                  update_root_task(task, routine, order_key, user_id)
                  Map.put(remaining, routine.name, rest)

                [] ->
                  create_root_task(routine, container_id, order_key, user_id)
                  remaining
              end
          end
        end)

      remaining_by_name |> Map.values() |> List.flatten() |> Enum.each(&delete_routine_task/1)

      # "000000" sorts before anything Task.order_key/1 can produce (pos >= 1),
      # so this can never collide with the reorderable set claimed above.
      if core_habits_task do
        Repo.update!(Ecto.Changeset.change(core_habits_task, order_key: "000000"))
      end

      Snapshots.upsert_today_snapshot(user_id)
      Sheetwork.PdfWorker.rerender_and_notify(user_id)
      broadcast_template_changed()
    end)
  end

  defp create_root_task(routine, container_id, order_key, user_id) do
    {:ok, task} =
      %Task{}
      |> Ecto.Changeset.change(
        text: routine.name,
        kind: routine.kind,
        container_id: container_id,
        order_key: order_key,
        only_tags: routine.only_tags || [],
        except_tags: routine.except_tags || [],
        highlight: routine.highlight || false,
        important: routine.important || false,
        col_num: routine.col_num
      )
      |> Repo.insert()

    TemplateRoutines.persist_tasks(routine.tasks || [], container_id, task.id, user_id)
    task
  end

  defp update_root_task(%Task{} = task, routine, order_key, user_id) do
    child_ids = Repo.all(from t in Task, where: t.parent_id == ^task.id, select: t.id)

    if child_ids != [] do
      grandchild_ids = Repo.all(from t in Task, where: t.parent_id in ^child_ids, select: t.id)
      if grandchild_ids != [], do: Repo.delete_all(from t in Task, where: t.id in ^grandchild_ids)
      Repo.delete_all(from t in Task, where: t.id in ^child_ids)
    end

    {:ok, updated} =
      task
      |> Ecto.Changeset.change(
        text: routine.name,
        kind: routine.kind,
        order_key: order_key,
        only_tags: routine.only_tags || [],
        except_tags: routine.except_tags || [],
        highlight: routine.highlight || false,
        important: routine.important || false,
        col_num: routine.col_num
      )
      |> Repo.update()

    TemplateRoutines.persist_tasks(routine.tasks || [], task.container_id, task.id, user_id)
    updated
  end

  defp apply_routine_update(%Task{} = task, routine, user_id) do
    Repo.transaction(fn ->
      child_ids =
        Repo.all(from t in Task, where: t.parent_id == ^task.id, select: t.id)

      if child_ids != [] do
        grandchild_ids =
          Repo.all(from t in Task, where: t.parent_id in ^child_ids, select: t.id)

        if grandchild_ids != [] do
          Repo.delete_all(from t in Task, where: t.id in ^grandchild_ids)
        end

        Repo.delete_all(from t in Task, where: t.id in ^child_ids)
      end

      kind = routine.kind

      {:ok, updated} =
        task
        |> Ecto.Changeset.change(
          text: routine.name,
          kind: kind,
          only_tags: routine.only_tags,
          except_tags: routine.except_tags,
          highlight: routine.highlight || false,
          important: routine.important || false,
          col_num: routine.col_num
        )
        |> Repo.update()

      TemplateRoutines.persist_tasks(routine.tasks, task.container_id, task.id, user_id)

      updated
    end)
  end

  @routine_top_keys    ~w[routine name items only except highlight important column]
  @hint_block_top_keys ~w[hint_block hints only except]
  @core_habits_top_keys ~w[core_habits]
  @separator_top_keys  ~w[separator only except]
  @item_keys ~w[text important appointment core_task highlight hide_when_empty
                only_insert only except requires satisfies applies short_name items]
  @insert_keys   ~w[insert important only except]
  @separator_keys ~w[separator only except]
  @sep_type_keys  ~w[type name text only except]
  @hint_keys     ~w[text only except]

  defp validate_structure(map) do
    cond do
      Map.has_key?(map, "routine") or Map.has_key?(map, "name") ->
        with :ok <- check_unknown_keys(map, @routine_top_keys, "routine") do
          validate_item_list(List.wrap(map["items"] || []), :routine_item)
        end

      Map.has_key?(map, "hint_block") ->
        with :ok <- check_unknown_keys(map, @hint_block_top_keys, "hint_block") do
          validate_item_list(List.wrap(map["hints"] || []), :hint_item)
        end

      Map.has_key?(map, "core_habits") ->
        with :ok <- check_unknown_keys(map, @core_habits_top_keys, "core_habits") do
          validate_item_list(List.wrap(map["core_habits"] || []), :routine_item)
        end

      Map.has_key?(map, "separator") ->
        check_unknown_keys(map, @separator_top_keys, "separator")

      true ->
        {:error, "YAML must start with 'routine:', 'hint_block:', 'separator:', or 'core_habits:'"}
    end
  end

  defp validate_item_list(items, kind) do
    Enum.reduce_while(items, :ok, fn item, :ok ->
      case validate_item(item, kind) do
        :ok    -> {:cont, :ok}
        error  -> {:halt, error}
      end
    end)
  end

  defp validate_item(item, :hint_item) when is_binary(item), do: :ok
  defp validate_item(%{"text" => _} = item, :hint_item),
    do: check_unknown_keys(item, @hint_keys, "hint")
  defp validate_item(item, :hint_item) when is_map(item),
    do: {:error, "unknown hint shape — valid keys are: #{Enum.join(@hint_keys, ", ")}. Got: #{Enum.join(Map.keys(item), ", ")}"}

  defp validate_item(item, :routine_item) when is_binary(item), do: :ok

  defp validate_item(%{"insert" => _} = item, :routine_item),
    do: check_unknown_keys(item, @insert_keys, "insert item")

  defp validate_item(%{"separator" => _} = item, :routine_item),
    do: check_unknown_keys(item, @separator_keys, "separator")

  defp validate_item(%{"type" => "separator"} = item, :routine_item),
    do: check_unknown_keys(item, @sep_type_keys, "separator")

  defp validate_item(%{"text" => _} = item, :routine_item) do
    with :ok <- check_unknown_keys(item, @item_keys, "item") do
      validate_item_list(List.wrap(item["items"] || []), :routine_item)
    end
  end

  defp validate_item(item, :routine_item) when is_map(item),
    do: {:error, "unknown item shape — expected 'text:', 'insert:', or 'separator:'. Got: #{Enum.join(Map.keys(item), ", ")}"}

  defp check_unknown_keys(map, allowed, context) do
    case Map.keys(map) -- allowed do
      []      -> :ok
      unknown -> {:error, "unknown key(s) in #{context}: #{Enum.join(unknown, ", ")}"}
    end
  end

  defp validate_slot_names(map, user_id) do
    slot_names = collect_insert_names(map) |> Enum.uniq()

    case slot_names do
      [] -> :ok
      names ->
        registered = Repo.all(from st in SlotTrack,
          where: st.name in ^names and st.user_id == ^user_id, select: st.name)
        unknown = names -- registered
        if unknown == [] do
          :ok
        else
          {:error, "Unknown slot(s): #{Enum.join(unknown, ", ")} — register them in the admin panel first"}
        end
    end
  end

  defp collect_insert_names(map) when is_map(map) do
    items = List.wrap(map["items"] || map["hints"] || [])
    Enum.flat_map(items, &collect_insert_names_from_item/1)
  end

  defp collect_insert_names_from_item(item) when is_binary(item), do: []
  defp collect_insert_names_from_item(%{"insert" => name} = item) when is_binary(name) do
    [name] ++ Enum.flat_map(List.wrap(item["items"] || []), &collect_insert_names_from_item/1)
  end
  defp collect_insert_names_from_item(%{"items" => items}) do
    Enum.flat_map(List.wrap(items), &collect_insert_names_from_item/1)
  end
  defp collect_insert_names_from_item(_), do: []

  defp delete_routine_task(%Task{} = task) do
    Repo.transaction(fn ->
      child_ids = Repo.all(from t in Task, where: t.parent_id == ^task.id, select: t.id)
      if child_ids != [] do
        Repo.delete_all(from t in Task, where: t.parent_id in ^child_ids)
        Repo.delete_all(from t in Task, where: t.id in ^child_ids)
      end
      Repo.delete!(task)
    end)
  end

  defp normalize_routine_map(%{"core_habits" => items} = _map) do
    %{"core_habits" => "Core Habits", "items" => List.wrap(items)}
  end

  defp normalize_routine_map(map), do: map

  defp serialize_core_habits_routine(%Task{} = task) do
    yaml = YamlCodec.serialize_core_habits(task)

    items =
      (task.children || [])
      |> Enum.sort_by(& &1.order_key)
      |> Enum.map(&serialize_item_preview/1)

    %{
      id: task.id,
      name: task.text,
      kind: task.kind,
      only_tags: task.only_tags,
      except_tags: task.except_tags,
      yaml: yaml,
      items: items
    }
  end

  defp serialize_routine(%Task{} = task, _container_id) do
    yaml = YamlCodec.serialize(task)

    items =
      (task.children || [])
      |> Enum.sort_by(& &1.order_key)
      |> Enum.map(&serialize_item_preview/1)

    %{
      id: task.id,
      name: task.text,
      kind: task.kind,
      only_tags: task.only_tags,
      except_tags: task.except_tags,
      yaml: yaml,
      items: items
    }
  end

  defp safe_children(list) when is_list(list), do: list
  defp safe_children(_), do: []

  defp serialize_item_preview(%Task{} = task) do
    children =
      safe_children(task.children)
      |> Enum.sort_by(& &1.order_key)
      |> Enum.map(&serialize_item_preview/1)

    slot_name = case task.slot_track do
      %Sheetwork.Schema.SlotTrack{name: n} when is_binary(n) -> n
      _ -> task.slot_name
    end
    base = %{
      text: task.text,
      kind: task.kind,
      slot_name: slot_name,
      important: task.important,
      only_tags: task.only_tags,
      except_tags: task.except_tags
    }
    if children == [], do: base, else: Map.put(base, :children, children)
  end

  defp serialize_routine_from_struct(%Sheetwork.Schema.Routine{} = routine) do
    tasks = (routine.tasks || []) |> Enum.sort_by(& &1.order_key)

    fake_task = %Task{
      text: routine.name,
      kind: routine.kind,
      only_tags: routine.only_tags || [],
      except_tags: routine.except_tags || [],
      col_num: routine.col_num,
      children: tasks
    }

    %{
      id: routine.id,
      name: routine.name,
      kind: routine.kind,
      only_tags: routine.only_tags || [],
      except_tags: routine.except_tags || [],
      yaml: YamlCodec.serialize(fake_task),
      items: Enum.map(tasks, &serialize_item_from_task/1)
    }
  end

  defp serialize_item_from_task(%Task{} = task) do
    children =
      safe_children(task.children)
      |> Enum.sort_by(& &1.order_key)
      |> Enum.map(&serialize_item_from_task/1)

    slot_name = case task.slot_track do
      %Sheetwork.Schema.SlotTrack{name: n} when is_binary(n) -> n
      _ -> task.slot_name
    end
    base = %{
      text: task.text,
      kind: task.kind,
      slot_name: slot_name,
      important: task.important,
      only_tags: task.only_tags || [],
      except_tags: task.except_tags || []
    }
    if children == [], do: base, else: Map.put(base, :children, children)
  end
end
