defmodule SheetworkWeb.UserSocket do
  @moduledoc false

  use Phoenix.Socket

  channel "file_watcher:*", SheetworkWeb.FileWatcherChannel
  channel "planner:*", SheetworkWeb.PlannerChannel

  @impl true
  def connect(%{"token" => token}, socket, _connect_info) do
    case Phoenix.Token.verify(socket, "user socket", token, max_age: 86_400) do
      {:ok, user_id} -> {:ok, assign(socket, :current_user_id, user_id)}
      {:error, _} -> :error
    end
  end

  def connect(_params, socket, _connect_info) do
    {:ok, socket}
  end

  @impl true
  def id(socket) do
    if uid = socket.assigns[:current_user_id] do
      "users_socket:#{uid}"
    end
  end
end
