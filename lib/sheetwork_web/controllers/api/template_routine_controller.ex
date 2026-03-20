defmodule SheetworkWeb.Api.TemplateRoutineController do
  use SheetworkWeb, :controller

  import Ecto.Query

  alias Sheetwork.{Repo, Importer, TaskMover}
  alias Sheetwork.Schema.{RoutineTemplate, Task}
  alias Sheetwork.TemplateRoutines.YamlCodec

  # GET /api/template
  # Returns all root routine tasks with yaml blob + item preview.
  def index(conn, _params) do
    case load_template() do
      nil ->
        json(conn, %{routines: []})

      {_template, container_id, root_tasks} ->
        routines = Enum.map(root_tasks, &serialize_routine(&1, container_id))
        json(conn, %{routines: routines})
    end
  end

  # PUT /api/template/routines/:id
  # Payload: %{"yaml" => "..."}
  def update(conn, %{"id" => id_str, "yaml" => yaml}) do
    with {:ok, task} <- fetch_template_task(id_str),
         {:ok, map} <- YamlCodec.parse(yaml),
         :ok <- validate_routine_map(map),
         routine <- Importer.build_daily_routine(map, %{}),
         {:ok, updated_task} <- apply_routine_update(task, routine) do
      updated_task = Repo.preload(updated_task, [children: :children], force: true)
      container_id = updated_task.container_id
      Phoenix.PubSub.broadcast(Sheetwork.PubSub, "worksheets:changed", %{path: "template"})
      json(conn, serialize_routine(updated_task, container_id))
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
  def reposition(conn, %{"id" => id_str, "position" => position}) when is_integer(position) do
    with {:ok, task} <- fetch_template_task(id_str),
         {:ok, _} <- TaskMover.move_and_reorder(task, task.container_id, position) do
      Phoenix.PubSub.broadcast(Sheetwork.PubSub, "worksheets:changed", %{path: "template"})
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

  # ── Helpers ──────────────────────────────────────────────────────────────

  defp load_template do
    case Repo.one(RoutineTemplate) do
      nil ->
        nil

      template ->
        template = Repo.preload(template, container: [tasks: [children: :children]])
        container_id = template.container_id

        root_tasks =
          template.container.tasks
          |> Enum.filter(&is_nil(&1.parent_id))
          |> Enum.reject(&(&1.text in ["Core Habits", "Reflection"]))
          |> Enum.sort_by(& &1.order_key)

        {template, container_id, root_tasks}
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
          separator: routine.separator
        )
        |> Repo.update()

      # Insert new children
      Importer.persist_tasks(routine.tasks, task.container_id, task.id)

      updated
    end)
  end

  defp validate_routine_map(map) do
    if Map.has_key?(map, "routine") or Map.has_key?(map, "hint_block") or Map.has_key?(map, "name") do
      :ok
    else
      {:error, "YAML must start with 'routine:' or 'hint_block:'"}
    end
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

    base = %{
      text: task.text,
      kind: task.kind,
      slot_name: task.slot_name,
      important: task.important,
      only_tags: task.only_tags,
      except_tags: task.except_tags
    }
    if children == [], do: base, else: Map.put(base, :children, children)
  end
end
