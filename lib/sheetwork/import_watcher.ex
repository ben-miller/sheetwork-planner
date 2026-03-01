defmodule Sheetwork.ImportWatcher do
  @moduledoc """
  Listens for worksheet file changes and re-imports affected weeks automatically.

  Debounces rapid editor events (editors often fire multiple events per save)
  with a short timer before running the import.

  Also runs a startup sync: any weekly YAML file newer than its DB record is
  re-imported, so editing YAMLs while the server is down is not a problem.
  """
  use GenServer
  require Logger

  import Ecto.Query

  alias Sheetwork.Repo
  alias Sheetwork.Schema.Week

  @topic "worksheets:changed"
  @debounce_ms 300

  def start_link(_), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)

  @impl true
  def init(state) do
    Phoenix.PubSub.subscribe(Sheetwork.PubSub, @topic)
    send(self(), :startup_sync)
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

        if is_nil(ws) do
          {:noreply, timers}
        else
          instances = Path.wildcard(Path.join([ws, "worksheets", "**", "week-*.yml"]))
          {:noreply, Enum.reduce(instances, timers, &schedule_import(&2, &1))}
        end

      true ->
        {:noreply, timers}
    end
  end

  def handle_info({:import, path}, timers) do
    ws = Application.get_env(:sheetwork, :worksheets_path)
    Logger.info("[ImportWatcher] Re-importing #{Path.basename(path)}")

    try do
      case Sheetwork.Importer.import_weekly(path, root_dir: ws) do
        {:ok, week} ->
          Logger.info("[ImportWatcher] Done.")
          Phoenix.PubSub.broadcast(Sheetwork.PubSub, "weeks:imported", {:imported, week.start_date})

        {:error, e} ->
          Logger.error("[ImportWatcher] Failed: #{inspect(e)}")
      end
    rescue
      e -> Logger.error("[ImportWatcher] Exception importing #{Path.basename(path)}: #{Exception.message(e)}")
    end

    {:noreply, Map.delete(timers, path)}
  end

  def handle_info(:startup_sync, timers) do
    ws = Application.get_env(:sheetwork, :worksheets_path)

    if is_nil(ws) do
      {:noreply, timers}
    else
      instances = Path.wildcard(Path.join([ws, "worksheets", "**", "week-*.yml"]))

      stale =
        try do
          db_times =
            Repo.all(from w in Week, select: {w.start_date, w.inserted_at})
            |> Map.new(fn {d, t} -> {d, DateTime.to_unix(t)} end)

          Enum.filter(instances, fn path ->
            with [_, date_str] <- Regex.run(~r/week-(\d{4}-\d{2}-\d{2})\.yml$/, path),
                 {:ok, date} <- Date.from_iso8601(date_str),
                 {:ok, %{mtime: mtime}} <- File.stat(path, time: :posix) do
              mtime > Map.get(db_times, date, 0)
            else
              _ -> false
            end
          end)
        rescue
          _ -> []
        end

      if stale != [] do
        Logger.info("[ImportWatcher] Startup sync: #{length(stale)} stale week(s)")
      end

      {:noreply, Enum.reduce(stale, timers, &schedule_import(&2, &1))}
    end
  end

  def handle_info(_msg, state), do: {:noreply, state}

  defp schedule_import(timers, path) do
    if ref = Map.get(timers, path), do: Process.cancel_timer(ref)
    ref = Process.send_after(self(), {:import, path}, @debounce_ms)
    Map.put(timers, path, ref)
  end
end
