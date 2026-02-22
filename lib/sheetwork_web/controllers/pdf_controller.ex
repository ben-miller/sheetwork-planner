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
      doc = Sheetwork.Doc.Builder.from_yaml_file(path, root_dir: ws)
      pdf = Sheetwork.PdfWorker.render(category, name, doc)

      conn
      |> put_resp_content_type("application/pdf")
      |> put_resp_header("content-disposition", ~s(inline; filename="#{name}.pdf"))
      |> send_resp(200, pdf)
    end
  end
end
