defmodule SheetworkWeb.PdfController do
  use SheetworkWeb, :controller

  def hello(conn, _params) do
    pdf = Sheetwork.Pdf.render_hello()

    conn
    |> put_resp_content_type("application/pdf")
    |> put_resp_header("content-disposition", ~s(inline; filename="hello.pdf"))
    |> send_resp(200, pdf)
  end

  def index(conn, _params) do
    ws = Application.fetch_env!(:sheetwork, :worksheets_path)
    weekly_dir = Path.join(ws, "worksheets/weekly")

    names =
      weekly_dir
      |> File.ls!()
      |> Enum.filter(&String.ends_with?(&1, ".yml"))
      |> Enum.map(&String.replace_suffix(&1, ".yml", ""))
      |> Enum.sort(:desc)

    render(conn, :index, names: names)
  end

  def weekly(conn, %{"name" => name}) do
    ws = Application.fetch_env!(:sheetwork, :worksheets_path)
    path = Path.join([ws, "worksheets/weekly", "#{name}.yml"])

    unless File.exists?(path) do
      conn |> send_resp(404, "not found") |> halt()
    else
      doc = Sheetwork.Doc.Builder.from_yaml_file(path, root_dir: ws)
      pdf = Sheetwork.Pdf.render(doc)

      conn
      |> put_resp_content_type("application/pdf")
      |> put_resp_header("content-disposition", ~s(inline; filename="#{name}.pdf"))
      |> send_resp(200, pdf)
    end
  end
end
