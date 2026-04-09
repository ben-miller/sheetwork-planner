defmodule SheetworkWeb.Api.DocumentController do
  use SheetworkWeb, :controller

  import Ecto.Query

  alias Sheetwork.Repo
  alias Sheetwork.Schema.Document
  alias Sheetwork.Doc.Builder
  alias Sheetwork.Pdf

  # GET /api/documents
  def index(conn, _params) do
    docs =
      Repo.all(from d in Document, order_by: [d.category, d.title])
      |> Enum.map(fn d ->
        %{id: d.id, slug: d.slug, title: d.title, category: d.category,
          updated_at: d.updated_at}
      end)

    json(conn, %{documents: docs})
  end

  # GET /api/documents/:id
  def show(conn, %{"id" => id}) do
    case fetch_doc(id) do
      nil -> conn |> send_resp(404, "not found") |> halt()
      doc -> json(conn, %{document: serialize(doc)})
    end
  end

  # POST /api/documents
  def create(conn, %{"document" => params}) do
    case %Document{} |> Document.changeset(params) |> Repo.insert() do
      {:ok, doc} ->
        conn |> put_status(201) |> json(%{document: serialize(doc)})
      {:error, changeset} ->
        conn |> put_status(422) |> json(%{errors: format_errors(changeset)})
    end
  end

  # PUT /api/documents/:id
  def update(conn, %{"id" => id, "document" => params}) do
    case fetch_doc(id) do
      nil ->
        conn |> send_resp(404, "not found") |> halt()
      doc ->
        case doc |> Document.changeset(params) |> Repo.update() do
          {:ok, updated} -> json(conn, %{document: serialize(updated)})
          {:error, changeset} ->
            conn |> put_status(422) |> json(%{errors: format_errors(changeset)})
        end
    end
  end

  # DELETE /api/documents/:id
  def delete(conn, %{"id" => id}) do
    case fetch_doc(id) do
      nil -> conn |> send_resp(404, "not found") |> halt()
      doc ->
        Repo.delete!(doc)
        send_resp(conn, 204, "")
    end
  end

  # GET /api/documents/:id/pdf
  def pdf(conn, %{"id" => id}) do
    case fetch_doc(id) do
      nil ->
        conn |> send_resp(404, "not found") |> halt()
      doc ->
        case Builder.from_yaml_string(doc.yaml_content) do
          {:ok, built_doc} ->
            case Pdf.render(built_doc) do
              pdf when is_binary(pdf) ->
                conn
                |> put_resp_content_type("application/pdf")
                |> put_resp_header("content-disposition", ~s(inline; filename="#{doc.slug}.pdf"))
                |> put_resp_header("cache-control", "no-store")
                |> send_resp(200, pdf)
              err ->
                conn |> send_resp(500, "render failed: #{inspect(err)}") |> halt()
            end
          {:error, reason} ->
            conn |> send_resp(422, "YAML parse error: #{inspect(reason)}") |> halt()
        end
    end
  end

  defp fetch_doc(id) when is_binary(id) do
    case Integer.parse(id) do
      {int_id, ""} -> Repo.get(Document, int_id)
      _ -> Repo.get_by(Document, slug: id)
    end
  end

  defp serialize(doc) do
    %{id: doc.id, slug: doc.slug, title: doc.title, category: doc.category,
      yaml_content: doc.yaml_content, updated_at: doc.updated_at}
  end

  defp format_errors(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {msg, opts} ->
      Enum.reduce(opts, msg, fn {key, value}, acc ->
        String.replace(acc, "%{#{key}}", to_string(value))
      end)
    end)
  end
end
