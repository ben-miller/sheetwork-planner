defmodule SheetworkWeb.Api.UserController do
  use SheetworkWeb, :controller

  def me(conn, _params) do
    case conn.assigns[:current_scope] do
      %{user: user} -> json(conn, %{user: %{id: user.id, email: user.email}})
      nil -> json(conn, %{user: nil})
    end
  end
end
