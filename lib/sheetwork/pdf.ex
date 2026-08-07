defmodule Sheetwork.Pdf do
  @moduledoc "Rust NIF wrapper that renders a resolved `%Sheetwork.Doc{}` to PDF bytes via the Typst engine."

  use Rustler, otp_app: :sheetwork, crate: "sheetwork_pdf"

  @doc """
  Renders a minimal hardcoded "Hello from Typst." document and returns the PDF bytes.
  Used as a smoke test to verify the Rust NIF is wired up correctly.
  """
  def render_hello(), do: :erlang.nif_error(:nif_not_loaded)

  @doc """
  Renders a resolved `%Sheetwork.Doc{}` to PDF bytes.

  Reads `sheetwork_typst_path` from application config to locate the
  sheetwork-typst Typst package used for visual rendering.
  """
  def render(%Sheetwork.Doc{} = doc) do
    package_path = Application.fetch_env!(:sheetwork, :sheetwork_typst_path)
    render(Sheetwork.Doc.to_json(doc), package_path)
  end

  @doc """
  Renders a JSON-encoded resolved doc to PDF bytes.

  `doc_json` — JSON string (output of `Sheetwork.Doc.to_json/1`)
  `package_path` — filesystem path to the sheetwork-typst package directory
  """
  def render(_doc_json, _package_path), do: :erlang.nif_error(:nif_not_loaded)
end
