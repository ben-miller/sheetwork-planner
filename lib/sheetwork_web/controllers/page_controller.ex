defmodule SheetworkWeb.PageController do
  use SheetworkWeb, :controller

  def admin_redirect(conn, _params) do
    redirect(conn, to: ~p"/admin/inspect")
  end

  def spa(conn, _params) do
    index_path = Application.app_dir(:sheetwork, "priv/static/app/index.html")

    if File.exists?(index_path) do
      csrf_token = Plug.CSRFProtection.get_csrf_token()
      html = File.read!(index_path)
             |> String.replace("<head>", ~s(<head><meta name="csrf-token" content="#{csrf_token}">), global: false)

      conn
      |> put_resp_header("content-type", "text/html; charset=utf-8")
      |> send_resp(200, html)
    else
      conn
      |> put_status(200)
      |> html("""
      <!DOCTYPE html>
      <html>
      <head><title>Sheetwork</title></head>
      <body style="font-family: monospace; padding: 2rem;">
        <h1>React app not built</h1>
        <p>Run: <code>cd assets && npm install && npm run build</code></p>
        <p>For development, run: <code>cd assets && npm run dev</code> and navigate to <a href="http://localhost:5173">localhost:5173</a></p>
      </body>
      </html>
      """)
    end
  end
end
