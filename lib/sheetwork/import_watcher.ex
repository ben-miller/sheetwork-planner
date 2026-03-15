defmodule Sheetwork.ImportWatcher do
  @moduledoc """
  Watches for changes to the weekly.yml template and re-syncs all DB weeks.

  When weekly.yml (or any other .yml in the watch dirs) changes, every week
  in the database has its routines/schedule refreshed from the template.
  Insertion tasks added via the planner are preserved.

  Debounces rapid editor events with a short timer before running the sync.
  """
  use GenServer
  require Logger

  import Ecto.Query
  alias Sheetwork.{Repo, WeekFactory}
  alias Sheetwork.Schema.Week

  @topic "worksheets:changed"
  @debounce_ms 400
  @timer_key :sync

  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @impl true
  def init(_) do
    Phoenix.PubSub.subscribe(Sheetwork.PubSub, @topic)
    {:ok, nil}
  end

  @weekly_template_pattern ~r/templates[\/\\]weekly\.yml$/

  @impl true
  def handle_info(%{path: path}, timer) do
    if String.ends_with?(path, ".yml") do
      if Regex.match?(@weekly_template_pattern, path) do
        if timer, do: Process.cancel_timer(timer)
        {:noreply, Process.send_after(self(), @timer_key, @debounce_ms)}
      else
        # Non-weekly .yml: ETS already cleared by PdfWorker, just notify frontend
        Phoenix.PubSub.broadcast(Sheetwork.PubSub, "pdf:invalidated", %{path: path})
        {:noreply, timer}
      end
    else
      {:noreply, timer}
    end
  end

  def handle_info(@timer_key, _timer) do
    Logger.info("[ImportWatcher] weekly.yml changed — resyncing all weeks")

    Repo.all(from w in Week, select: w.start_date)
    |> Enum.each(fn start_date ->
      case WeekFactory.create(start_date) do
        {:ok, _} -> :ok
        {:error, e} -> Logger.error("[ImportWatcher] Failed to sync #{start_date}: #{inspect(e)}")
      end
    end)

    Logger.info("[ImportWatcher] Resync complete")
    :ets.delete_all_objects(:pdf_cache)
    Phoenix.PubSub.broadcast(Sheetwork.PubSub, "pdf:invalidated", %{path: "weekly.yml"})
    {:noreply, nil}
  end

  def handle_info(_msg, state), do: {:noreply, state}
end
