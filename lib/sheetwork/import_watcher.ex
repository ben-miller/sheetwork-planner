defmodule Sheetwork.ImportWatcher do
  @moduledoc """
  Listens for worksheet file changes and re-imports affected weeks automatically.

  Debounces rapid editor events (editors often fire multiple events per save)
  with a short timer before running the import.
  """
  use GenServer
  require Logger

  @topic "worksheets:changed"
  @debounce_ms 300

  def start_link(_), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)

  @impl true
  def init(state) do
    Phoenix.PubSub.subscribe(Sheetwork.PubSub, @topic)
    {:ok, state}
  end

  @instance_pattern ~r/week-\d{4}-\d{2}-\d{2}\.yml$/

  # state is a map of path => timer_ref for pending imports
  @impl true
  def handle_info(%{path: path}, timers) do
    cond do
      Regex.match?(@instance_pattern, path) ->
        {:noreply, schedule_import(timers, path)}

      String.ends_with?(path, ".yml") ->
        ws = Application.get_env(:sheetwork, :worksheets_path)
        instances = Path.wildcard(Path.join([ws, "worksheets", "**", "week-*.yml"]))
        {:noreply, Enum.reduce(instances, timers, &schedule_import(&2, &1))}

      true ->
        {:noreply, timers}
    end
  end

  def handle_info({:import, path}, timers) do
    ws = Application.get_env(:sheetwork, :worksheets_path)
    Logger.info("[ImportWatcher] Re-importing #{Path.basename(path)}")

    case Sheetwork.Importer.import_weekly(path, root_dir: ws) do
      {:ok, week} ->
        Logger.info("[ImportWatcher] Done.")
        Phoenix.PubSub.broadcast(Sheetwork.PubSub, "weeks:imported", {:imported, week.start_date})

      {:error, e} ->
        Logger.error("[ImportWatcher] Failed: #{inspect(e)}")
    end

    {:noreply, Map.delete(timers, path)}
  end

  def handle_info(_msg, state), do: {:noreply, state}

  defp schedule_import(timers, path) do
    if ref = Map.get(timers, path), do: Process.cancel_timer(ref)
    ref = Process.send_after(self(), {:import, path}, @debounce_ms)
    Map.put(timers, path, ref)
  end
end
