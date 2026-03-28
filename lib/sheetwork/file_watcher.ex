defmodule Sheetwork.FileWatcher do
  @moduledoc "GenServer that watches worksheet directories and broadcasts change events over PubSub."

  use GenServer
  require Logger

  @topic "worksheets:changed"

  def start_link(_opts), do: GenServer.start_link(__MODULE__, [], name: __MODULE__)

  @impl true
  def init([]) do
    dirs = Application.get_env(:sheetwork, :watch_dirs, [])

    if dirs == [] do
      {:ok, nil}
    else
      Logger.info("[FileWatcher] Watching: #{inspect(dirs)}")
      {:ok, fs_pid} = FileSystem.start_link(dirs: dirs)
      FileSystem.subscribe(fs_pid)
      {:ok, fs_pid}
    end
  end

  @impl true
  def handle_info({:file_event, _pid, {path, events}}, state) do
    Logger.debug("[FileWatcher] event #{inspect(events)} #{path}")
    Phoenix.PubSub.broadcast(Sheetwork.PubSub, @topic, %{path: path})
    {:noreply, state}
  end

  def handle_info(_msg, state), do: {:noreply, state}
end
