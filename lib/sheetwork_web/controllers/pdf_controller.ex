defmodule SheetworkWeb.PdfController do
  use SheetworkWeb, :controller

  def hello(conn, _params) do
    pdf = Sheetwork.Pdf.render_hello()

    conn
    |> put_resp_content_type("application/pdf")
    |> put_resp_header("content-disposition", ~s(inline; filename="hello.pdf"))
    |> send_resp(200, pdf)
  end

  def show(conn, %{"category" => category, "name" => name}) do
    ws = Application.fetch_env!(:sheetwork, :worksheets_path)
    path = Path.join([ws, "worksheets", category, "#{name}.yml"])

    unless File.exists?(path) do
      conn |> send_resp(404, "not found") |> halt()
    else
      client_etag = List.first(get_req_header(conn, "if-none-match"))

      # ETS lookup — outside GenServer, no render needed if cached
      {pdf, etag} =
        case Sheetwork.PdfWorker.cached(category, name) do
          {pdf, etag} ->
            {pdf, etag}

          nil ->
            doc = Sheetwork.Doc.Builder.from_yaml_file(path, root_dir: ws)
            Sheetwork.PdfWorker.render(category, name, doc)
        end

      cond do
        not is_binary(pdf) ->
          send_resp(conn, 500, "render failed: #{inspect(pdf)}")

        client_etag && client_etag == etag ->
          send_resp(conn, 304, "")

        true ->
          conn
          |> put_resp_content_type("application/pdf")
          |> put_resp_header("content-disposition", ~s(inline; filename="#{name}.pdf"))
          |> put_resp_header("cache-control", "private, no-cache")
          |> maybe_put_etag(etag)
          |> send_resp(200, pdf)
      end
    end
  end

  defp maybe_put_etag(conn, nil), do: conn
  defp maybe_put_etag(conn, etag), do: put_resp_header(conn, "etag", etag)
end
