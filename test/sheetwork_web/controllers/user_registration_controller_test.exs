defmodule SheetworkWeb.UserRegistrationControllerTest do
  use SheetworkWeb.ConnCase, async: true

  import Sheetwork.AccountsFixtures

  describe "POST /users/register" do
    @tag :capture_log
    test "creates account and redirects to sent page", %{conn: conn} do
      email = unique_user_email()

      conn =
        post(conn, ~p"/users/register", %{
          "user" => valid_user_attributes(email: email)
        })

      refute get_session(conn, :user_token)
      assert redirected_to(conn) == ~p"/users/log-in?sent=1"
    end

    test "redirects with error query param for invalid data", %{conn: conn} do
      conn =
        post(conn, ~p"/users/register", %{
          "user" => %{"email" => "with spaces"}
        })

      assert redirected_to(conn) == ~p"/users/register?error=1"
    end
  end
end
