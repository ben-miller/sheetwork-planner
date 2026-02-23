defmodule SheetworkWeb.PageController do
  use SheetworkWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end

  def admin_redirect(conn, _params) do
    redirect(conn, to: ~p"/admin/inspect")
  end
end
