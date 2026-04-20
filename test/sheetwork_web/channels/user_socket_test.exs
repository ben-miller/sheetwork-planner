defmodule SheetworkWeb.UserSocketTest do
  use SheetworkWeb.ChannelCase, async: true

  import Sheetwork.AccountsFixtures

  alias SheetworkWeb.UserSocket

  setup do
    %{user: user_fixture()}
  end

  describe "connect/3" do
    test "accepts a valid Phoenix.Token", %{user: user} do
      token = Phoenix.Token.sign(SheetworkWeb.Endpoint, "user socket", user.id)

      assert {:ok, socket} =
               connect(UserSocket, %{"token" => token})

      assert socket.assigns.current_user_id == user.id
    end

    test "rejects an invalid token" do
      assert :error = connect(UserSocket, %{"token" => "bad_token"})
    end

    test "falls through to unauthenticated when no token provided" do
      assert {:ok, socket} = connect(UserSocket, %{})
      refute socket.assigns[:current_user_id]
    end
  end
end
