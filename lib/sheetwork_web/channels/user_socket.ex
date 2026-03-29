defmodule SheetworkWeb.UserSocket do
  @moduledoc false

  use Phoenix.Socket

  channel "file_watcher:*", SheetworkWeb.FileWatcherChannel
  channel "planner:*", SheetworkWeb.PlannerChannel

  @impl true
  def connect(_params, socket, _connect_info), do: {:ok, socket}

  @impl true
  def id(_socket), do: nil
end
