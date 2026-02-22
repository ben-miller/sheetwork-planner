defmodule Sheetwork.FileWatcher do
  use GenServer
  require Logger

  @topic "worksheets:changed"
  @watched_extensions ~w(.yml .typ)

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
  def handle_info({:file_event, _pid, {path, _events}}, state) do
    if Path.extname(path) in @watched_extensions do
      Phoenix.PubSub.broadcast(Sheetwork.PubSub, @topic, %{path: path})
    end

    {:noreply, state}
  end

  def handle_info(_msg, state), do: {:noreply, state}
end
