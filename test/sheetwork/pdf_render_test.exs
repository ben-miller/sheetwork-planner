defmodule Sheetwork.PdfRenderTest do
  # async: false — NIF font loader is global state; parallel renders are fine
  # but we don't want to race on first-load timing in tests.
  use ExUnit.Case, async: false

  alias Sheetwork.Doc
  alias Sheetwork.Doc.Builder
  alias Sheetwork.Pdf

  @weekly_yaml_path Path.expand("../fixtures/weekly_instance.yml", __DIR__)

  describe "Pdf.render/1" do
    test "renders weekly fixture successfully" do
      doc = Builder.from_yaml_file(@weekly_yaml_path)
      result = Pdf.render(doc)
      assert is_binary(result), "render failed: #{inspect(result)}"
      assert byte_size(result) > 10_000, "PDF suspiciously small (#{byte_size(result)} bytes)"
    end

    test "returns :compile_error for a doc missing required fields" do
      # weekly_render requires blanklist_width, reflection_item_height, days, etc.
      # A near-empty doc should trigger a Typst compile error.
      doc = %Doc{template: "weekly", data: %{"template" => "weekly"}}
      result = Pdf.render(doc)
      assert result == :compile_error
    end
  end
end
