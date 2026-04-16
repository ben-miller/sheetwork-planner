defmodule SheetworkWeb.UserRegistrationController do
  use SheetworkWeb, :controller

  alias Sheetwork.Accounts

  def create(conn, %{"user" => user_params}) do
    case Accounts.register_user(user_params) do
      {:ok, user} ->
        {:ok, _} =
          Accounts.deliver_login_instructions(
            user,
            &url(~p"/users/log-in/#{&1}")
          )

        conn
        |> redirect(to: ~p"/users/log-in?sent=1")

      {:error, _changeset} ->
        conn
        |> redirect(to: ~p"/users/register?error=1")
    end
  end
end
