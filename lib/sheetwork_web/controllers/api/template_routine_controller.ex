defmodule SheetworkWeb.Api.TemplateRoutineController do
  use SheetworkWeb, :controller

  import Ecto.Query

  alias Sheetwork.{Repo, Importer, TaskMover, TemplateRoutines}
  alias Sheetwork.Schema.{RoutineTemplate, Task, SlotTrack}
  alias Sheetwork.TemplateRoutines.{YamlCodec, Snapshots}

  defp broadcast_template_changed do
    Phoenix.PubSub.broadcast(Sheetwork.PubSub, "worksheets:changed", %{path: "template"})
  end

  # GET /api/template
  # Returns all root routine tasks with yaml blob + item preview.
  def index(conn, _params) do
    case load_template() do
      nil ->
        json(conn, %{routines: [], core_task: nil})

      {_template, container_id, root_tasks, core_habits_task} ->
        routines = Enum.map(root_tasks, &serialize_routine(&1, container_id))
        core_task = core_habits_task && serialize_core_habits_routine(core_habits_task)
        json(conn, %{routines: routines, core_task: core_task})
    end
  end

  # POST /api/template/routines
  # Payload: %{"name" => "..."}
  def create(conn, %{"name" => name}) when is_binary(name) and name != "" do
    case Repo.one(RoutineTemplate) do
      nil ->
        conn |> put_status(422) |> json(%{error: "No template configured"})

      template ->
        existing =
          Repo.one(
            from t in Task,
            where: t.container_id == ^template.container_id and is_nil(t.parent_id) and t.text == ^name
          )

        if existing do
          conn |> put_status(422) |> json(%{error: "A routine named \"#{name}\" already exists"})
        else

        max_key =
          Repo.one(
            from t in Task,
            where: t.container_id == ^template.container_id and is_nil(t.parent_id),
            select: max(t.order_key)
          ) || "0"

        order_key = next_order_key(max_key)

        {:ok, task} =
          %Task{}
          |> Ecto.Changeset.change(
            text: name,
            kind: :routine,
            container_id: template.container_id,
            order_key: order_key,
            only_tags: [],
            except_tags: []
          )
          |> Repo.insert()

        task = Repo.preload(task, [children: [:slot_track, children: :slot_track]], force: true)
        Snapshots.upsert_today_snapshot()
        Sheetwork.PdfWorker.rerender_and_notify()
        broadcast_template_changed()
        conn |> put_status(201) |> json(serialize_routine(task, template.container_id))
        end
    end
  end

  # DELETE /api/template/routines/:id
  def delete(conn, %{"id" => id_str}) do
    with {:ok, task} <- fetch_template_task(id_str),
         {:ok, _} <- delete_routine_task(task) do
      Snapshots.upsert_today_snapshot()
      Sheetwork.PdfWorker.rerender_and_notify()
      broadcast_template_changed()
      json(conn, %{ok: true})
    else
      {:error, :not_found} ->
        conn |> put_status(404) |> json(%{error: "Routine not found"})
      {:error, :not_in_template} ->
        conn |> put_status(403) |> json(%{error: "Task is not in the routine template"})
      {:error, reason} ->
        conn |> put_status(422) |> json(%{error: inspect(reason)})
    end
  end

  # PUT /api/template/routines/:id
  # Payload: %{"yaml" => "..."}
  def update(conn, %{"id" => id_str, "yaml" => yaml}) do
    with {:ok, task} <- fetch_template_task(id_str),
         {:ok, map} <- YamlCodec.parse(yaml),
         :ok <- validate_structure(map),
         :ok <- validate_slot_names(map),
         routine <- Importer.build_daily_routine(normalize_routine_map(map), %{}),
         {:ok, updated_task} <- apply_routine_update(task, routine) do
      updated_task = Repo.preload(updated_task, [children: [:slot_track, children: :slot_track]], force: true)
      container_id = updated_task.container_id
      Snapshots.upsert_today_snapshot()
      Sheetwork.PdfWorker.rerender_and_notify()
      broadcast_template_changed()
      serialized =
        if updated_task.text == "Core Habits" do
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

      {:error, reason} ->
        conn |> put_status(422) |> json(%{error: inspect(reason)})
    end
  end

  # PUT /api/template/routines/:id/position
  # Payload: %{"position" => int}
  # `position` is 1-based among the *visible* routines (Core Habits excluded).
  # We translate it to an absolute position before calling move_and_reorder.
  def reposition(conn, %{"id" => id_str, "position" => position}) when is_integer(position) do
    with {:ok, task} <- fetch_template_task(id_str) do
      abs_position = visible_to_absolute_position(task, position)
      with {:ok, _} <- TaskMover.move_and_reorder(task, task.container_id, abs_position) do
        Snapshots.upsert_today_snapshot()
        Sheetwork.PdfWorker.rerender_and_notify()
        broadcast_template_changed()
        json(conn, %{ok: true})
      else
        {:error, :not_found} ->
          conn |> put_status(404) |> json(%{error: "Routine not found"})

        {:error, :not_in_template} ->
          conn |> put_status(403) |> json(%{error: "Task is not in the routine template"})

        {:error, reason} ->
          conn |> put_status(422) |> json(%{error: inspect(reason)})
      end
    else
      {:error, :not_found} ->
        conn |> put_status(404) |> json(%{error: "Routine not found"})

      {:error, :not_in_template} ->
        conn |> put_status(403) |> json(%{error: "Task is not in the routine template"})
    end
  end

  # Translate a 1-based visible position (Core Habits excluded) to a
  # 1-based absolute position among all root tasks (as used by move_and_reorder).
  defp visible_to_absolute_position(%Task{id: task_id, container_id: container_id}, visible_pos) do
    excluded = ["Core Habits"]

    others =
      Repo.all(
        from t in Task,
          where: t.container_id == ^container_id and is_nil(t.parent_id) and t.id != ^task_id,
          order_by: t.order_key,
          select: %{text: t.text}
      )

    # Build a list of 1-based absolute positions for each visible (non-excluded) task in others.
    visible_abs_positions =
      others
      |> Enum.with_index(1)
      |> Enum.reject(fn {t, _} -> t.text in excluded end)
      |> Enum.map(fn {_, abs} -> abs end)

    case Enum.at(visible_abs_positions, visible_pos - 1) do
      nil -> length(others) + 1  # beyond end — append after all others
      abs -> abs
    end
  end

  # GET /api/template/snapshots?dates[]=2026-03-18&dates[]=2026-03-19
  def snapshots(conn, %{"dates" => dates}) when is_list(dates) do
    result = Map.new(dates, fn date_str ->
      date = Date.from_iso8601!(date_str)
      routines =
        TemplateRoutines.load_for_date(date)
        |> Enum.reject(&(&1.name == "Core Habits"))
      serialized = Enum.map(routines, &serialize_routine_from_struct/1)
      {date_str, serialized}
    end)
    json(conn, result)
  end

  def snapshots(conn, _params) do
    json(conn, %{})
  end

  # ── Helpers ──────────────────────────────────────────────────────────────

  defp load_template do
    case Repo.one(RoutineTemplate) do
      nil ->
        nil

      template ->
        template = Repo.preload(template, container: [tasks: [children: [:slot_track, children: :slot_track]]])
        container_id = template.container_id

        all_roots =
          template.container.tasks
          |> Enum.filter(&is_nil(&1.parent_id))

        core_habits_task = Enum.find(all_roots, &(&1.text == "Core Habits"))

        root_tasks =
          all_roots
          |> Enum.reject(&(&1.text == "Core Habits"))
          |> Enum.sort_by(& &1.order_key)

        {template, container_id, root_tasks, core_habits_task}
    end
  end

  defp fetch_template_task(id_str) do
    id = String.to_integer(id_str)

    case Repo.get(Task, id) do
      nil ->
        {:error, :not_found}

      task ->
        case Repo.one(RoutineTemplate) do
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

  defp apply_routine_update(%Task{} = task, routine) do
    Repo.transaction(fn ->
      # Delete grandchildren first, then children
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

      # Determine new kind from the parsed routine
      kind = routine.kind

      # Update root task
      {:ok, updated} =
        task
        |> Ecto.Changeset.change(
          text: routine.name,
          kind: kind,
          only_tags: routine.only_tags,
          except_tags: routine.except_tags,
          highlight: routine.highlight || false,
          important: routine.important || false
        )
        |> Repo.update()

      # Insert new children — persist_tasks auto-upserts slot_tracks and creates
      # insertion containers for all existing days when new slot names appear.
      Importer.persist_tasks(routine.tasks, task.container_id, task.id)

      updated
    end)
  end

  @routine_top_keys    ~w[routine name items only except highlight important]
  @hint_block_top_keys ~w[hint_block hints only except]
  @core_habits_top_keys ~w[core_habits]
  @separator_top_keys  ~w[separator]
  @item_keys ~w[text important appointment core_task highlight hide_when_empty
                only_insert only except requires prefers satisfies applies short_name items]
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

  # hint items
  defp validate_item(item, :hint_item) when is_binary(item), do: :ok
  defp validate_item(%{"text" => _} = item, :hint_item),
    do: check_unknown_keys(item, @hint_keys, "hint")
  defp validate_item(item, :hint_item) when is_map(item),
    do: {:error, "unknown hint shape — valid keys are: #{Enum.join(@hint_keys, ", ")}. Got: #{Enum.join(Map.keys(item), ", ")}"}

  # routine items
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

  defp validate_slot_names(map) do
    slot_names = collect_insert_names(map) |> Enum.uniq()

    case slot_names do
      [] -> :ok
      names ->
        registered = Repo.all(from st in SlotTrack, where: st.name in ^names, select: st.name)
        unknown = names -- registered
        if unknown == [] do
          :ok
        else
          {:error, "Unknown slot(s): #{Enum.join(unknown, ", ")} — register them in the admin panel first"}
        end
    end
  end

  # Recursively collect all insert: names from a parsed routine map.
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

  # When the YAML uses the core_habits: list format, normalize it to the
  # standard routine map so build_daily_routine can process it unchanged.
  # Increment the last order_key to append after all existing roots.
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

  defp next_order_key(max_key) do
    n = String.to_integer(max_key)
    String.pad_leading(Integer.to_string(n + 1), 6, "0")
  end

  defp normalize_routine_map(%{"core_habits" => items} = _map) do
    %{"routine" => "Core Habits", "items" => List.wrap(items)}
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

  # Serialize a %Routine{} struct (from snapshot deserialization or live template load).
  # This is distinct from serialize_routine/2 which takes a %Task{} with preloaded children.
  defp serialize_routine_from_struct(%Sheetwork.Schema.Routine{} = routine) do
    tasks = (routine.tasks || []) |> Enum.sort_by(& &1.order_key)

    # Synthesize a %Task{} so YamlCodec.serialize/1 can produce the YAML blob.
    fake_task = %Task{
      text: routine.name,
      kind: routine.kind,
      only_tags: routine.only_tags || [],
      except_tags: routine.except_tags || [],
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
