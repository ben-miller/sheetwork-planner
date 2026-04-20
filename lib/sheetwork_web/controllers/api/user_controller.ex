defmodule SheetworkWeb.Api.UserController do
  use SheetworkWeb, :controller

  def me(conn, _params) do
    case conn.assigns[:current_scope] do
      %{user: user} ->
        token = Phoenix.Token.sign(conn, "user socket", user.id)
        json(conn, %{user: %{id: user.id, email: user.email}, socket_token: token})

      nil ->
        json(conn, %{user: nil, socket_token: nil})
    end
  end
end
