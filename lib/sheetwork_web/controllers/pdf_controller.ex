defmodule SheetworkWeb.PdfController do
  use SheetworkWeb, :controller

  import Ecto.Query
  alias Sheetwork.{Repo, Schema.Week}
  alias SheetworkWeb.WeekSerializer

  def hello(conn, _params) do
    pdf = Sheetwork.Pdf.render_hello()

    conn
    |> put_resp_content_type("application/pdf")
    |> put_resp_header("content-disposition", ~s(inline; filename="hello.pdf"))
    |> send_resp(200, pdf)
  end

  def show(conn, %{"category" => "weekly", "name" => name}) do
    user_id = conn.assigns.current_scope.user.id
    client_etag = List.first(get_req_header(conn, "if-none-match"))

    {pdf, etag} =
      case Sheetwork.PdfWorker.cached("weekly", user_id, name) do
        {pdf, etag} ->
          {pdf, etag}

        nil ->
          with [_, date_str] <- Regex.run(~r/week-(\d{4}-\d{2}-\d{2})/, name),
               {:ok, date} <- Date.from_iso8601(date_str),
               %Week{id: week_id} <- Repo.one(from w in Week, where: w.start_date == ^date and w.user_id == ^user_id) do
            week = WeekSerializer.load_week_by_id(week_id)
            Sheetwork.PdfWorker.render("weekly", user_id, name, Sheetwork.Doc.Builder.from_week(week))
          else
            _ -> {nil, nil}
          end
      end

    if is_binary(pdf) do
      serve_pdf(conn, name, pdf, etag, client_etag)
    else
      conn |> send_resp(404, "not found") |> halt()
    end
  end

  def show(conn, %{"category" => category, "name" => name}) do
    ws = Application.fetch_env!(:sheetwork, :worksheets_path)
    path = Path.join([ws, "worksheets", category, "#{name}.yml"])

    unless File.exists?(path) do
      conn |> send_resp(404, "not found") |> halt()
    else
      client_etag = List.first(get_req_header(conn, "if-none-match"))

      {pdf, etag} =
        case Sheetwork.PdfWorker.cached(category, name) do
          {pdf, etag} -> {pdf, etag}
          nil -> Sheetwork.PdfWorker.render(category, name, Sheetwork.Doc.Builder.from_yaml_file(path, root_dir: ws))
        end

      serve_pdf(conn, name, pdf, etag, client_etag)
    end
  end

  defp serve_pdf(conn, name, pdf, etag, client_etag) do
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

  def range(conn, %{"from" => from_str, "to" => to_str}) do
    user_id = conn.assigns.current_scope.user.id
    with {:ok, from_date} <- Date.from_iso8601(from_str),
         {:ok, to_date} <- Date.from_iso8601(to_str) do
      name = "#{user_id}_#{from_str}_#{to_str}"
      client_etag = List.first(get_req_header(conn, "if-none-match"))

      {pdf, etag} =
        case Sheetwork.PdfWorker.cached("range", name) do
          {pdf, etag} -> {pdf, etag}
          nil -> Sheetwork.PdfWorker.render("range", name, Sheetwork.Doc.Builder.from_date_range(from_date, to_date, user_id))
        end

      if is_binary(pdf) do
        serve_pdf(conn, name, pdf, etag, client_etag)
      else
        conn |> send_resp(404, "not found") |> halt()
      end
    else
      _ -> conn |> put_status(400) |> json(%{error: "Invalid date format"})
    end
  end

  def range(conn, _params) do
    conn |> put_status(400) |> json(%{error: "from and to are required"})
  end

  defp maybe_put_etag(conn, nil), do: conn
  defp maybe_put_etag(conn, etag), do: put_resp_header(conn, "etag", etag)
end
