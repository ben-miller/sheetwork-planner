defmodule Sheetwork.PdfWorkerTest do
  use ExUnit.Case, async: false

  alias Sheetwork.PdfWorker

  @table :pdf_cache

  setup do
    # Unique ETS key per test to avoid cross-test interference.
    # The application's PdfWorker singleton owns the :pdf_cache table.
    key = {"test", "pdf-worker-#{System.unique_integer([:positive])}"}
    on_exit(fn -> :ets.delete(@table, key) end)
    %{key: key}
  end

  describe "cached/2" do
    test "returns nil on cache miss", %{key: {cat, name}} do
      assert PdfWorker.cached(cat, name) == nil
    end

    test "returns {pdf, etag} on cache hit", %{key: {cat, name}} do
      :ets.insert(@table, {{cat, name}, "FAKEPDF", "\"etag-abc\""})
      assert PdfWorker.cached(cat, name) == {"FAKEPDF", "\"etag-abc\""}
    end
  end

  describe "render/3" do
    test "returns cached value without calling GenServer (doc arg ignored)", %{key: {cat, name}} do
      :ets.insert(@table, {{cat, name}, "CACHED", "\"etag-xyz\""})
      # Pass nil as doc — GenServer would crash trying to render nil,
      # so if this returns successfully the ETS fast path was taken.
      assert PdfWorker.render(cat, name, nil) == {"CACHED", "\"etag-xyz\""}
    end
  end

  describe "file change broadcast" do
    test "clears all ETS entries on worksheets:changed PubSub message", %{key: {cat, name}} do
      :ets.insert(@table, {{cat, name}, "PDF", "\"etag\""})
      assert :ets.lookup(@table, {cat, name}) != []

      Phoenix.PubSub.broadcast(Sheetwork.PubSub, "worksheets:changed", %{path: "any"})

      # Wait for PdfWorker to process the message before asserting.
      :sys.get_state(PdfWorker)

      assert :ets.lookup(@table, {cat, name}) == []
    end
  end
end
