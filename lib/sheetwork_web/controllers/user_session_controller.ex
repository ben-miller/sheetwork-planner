defmodule SheetworkWeb.UserSessionController do
  use SheetworkWeb, :controller

  alias Sheetwork.Accounts
  alias SheetworkWeb.UserAuth

  # magic link login
  def create(conn, %{"user" => %{"token" => token} = user_params}) do
    case Accounts.login_user_by_magic_link(token) do
      {:ok, {user, _expired_tokens}} ->
        conn
        |> UserAuth.log_in_user(user, user_params)

      {:error, :not_found} ->
        conn
        |> redirect(to: ~p"/users/log-in?expired=1")
    end
  end

  # email + password login
  def create(conn, %{"user" => %{"email" => email, "password" => password} = user_params}) do
    if user = Accounts.get_user_by_email_and_password(email, password) do
      conn
      |> UserAuth.log_in_user(user, user_params)
    else
      # In order to prevent user enumeration attacks, don't disclose whether the email is registered.
      conn
      |> redirect(to: ~p"/users/log-in?error=invalid")
    end
  end

  # magic link request
  def create(conn, %{"user" => %{"email" => email}}) do
    if user = Accounts.get_user_by_email(email) do
      Accounts.deliver_login_instructions(
        user,
        &url(~p"/users/log-in/#{&1}")
      )
    end

    conn
    |> redirect(to: ~p"/users/log-in?sent=1")
  end

  def delete(conn, _params) do
    conn
    |> put_flash(:info, "Logged out successfully.")
    |> UserAuth.log_out_user()
  end
end
