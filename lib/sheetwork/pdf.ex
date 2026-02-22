defmodule Sheetwork.Pdf do
  use Rustler, otp_app: :sheetwork, crate: "sheetwork_pdf"

  @doc """
  Renders a minimal hardcoded "Hello from Typst." document and returns the PDF bytes.
  Used as a smoke test to verify the Rust NIF is wired up correctly.
  """
  def render_hello(), do: :erlang.nif_error(:nif_not_loaded)
end
