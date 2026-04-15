defmodule SheetworkWeb.UserSocket do
  @moduledoc false

  use Phoenix.Socket

  alias Sheetwork.Accounts

  channel "file_watcher:*", SheetworkWeb.FileWatcherChannel
  channel "planner:*", SheetworkWeb.PlannerChannel

  @impl true
  def connect(_params, socket, %{session: session}) do
    token = session["user_token"]

    case token && Accounts.get_user_by_session_token(token) do
      {user, _token_inserted_at} ->
        {:ok, assign(socket, :current_user_id, user.id)}

      _ ->
        :error
    end
  end

  # Fallback for connections without session info (e.g., FileWatcherChannel in dev).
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
