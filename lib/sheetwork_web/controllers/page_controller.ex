defmodule SheetworkWeb.PageController do
  use SheetworkWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end
end
