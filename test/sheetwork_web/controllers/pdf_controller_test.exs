defmodule SheetworkWeb.PdfControllerTest do
  use SheetworkWeb.ConnCase, async: false

  @table :pdf_cache
  @fixture_dir Path.expand("../../fixtures", __DIR__)

  setup do
    prev = Application.get_env(:sheetwork, :worksheets_path)
    Application.put_env(:sheetwork, :worksheets_path, @fixture_dir)
    on_exit(fn ->
      Application.put_env(:sheetwork, :worksheets_path, prev)
      :ets.match_delete(@table, {{"weekly", :_, :_}, :_, :_})
    end)
    :ok
  end

  setup :register_and_log_in_user

  describe "GET /worksheets/:category/:name" do
    test "returns 404 for non-existent worksheet", %{conn: conn} do
      conn = get(conn, "/worksheets/weekly/week-9999-01-01")
      assert conn.status == 404
    end

    test "returns 200 with PDF bytes and correct content-type for cached worksheet", %{conn: conn, user: user} do
      :ets.insert(@table, {{"weekly", user.id, "week-test"}, "FAKEPDF", nil})

      conn = get(conn, "/worksheets/weekly/week-test")

      assert conn.status == 200
      assert hd(get_resp_header(conn, "content-type")) =~ "application/pdf"
      assert conn.resp_body == "FAKEPDF"
    end

    test "returns 304 when client ETag matches cached ETag", %{conn: conn, user: user} do
      :ets.insert(@table, {{"weekly", user.id, "week-test"}, "FAKEPDF", ~s("etag-abc")})

      conn =
        conn
        |> put_req_header("if-none-match", ~s("etag-abc"))
        |> get("/worksheets/weekly/week-test")

      assert conn.status == 304
      assert conn.resp_body == ""
    end

    test "returns 200 (not 304) when client ETag does not match", %{conn: conn, user: user} do
      :ets.insert(@table, {{"weekly", user.id, "week-test"}, "FAKEPDF", ~s("etag-new")})

      conn =
        conn
        |> put_req_header("if-none-match", ~s("etag-old"))
        |> get("/worksheets/weekly/week-test")

      assert conn.status == 200
    end

    test "sets ETag response header when etag is present", %{conn: conn, user: user} do
      :ets.insert(@table, {{"weekly", user.id, "week-test"}, "FAKEPDF", ~s("etag-123")})

      conn = get(conn, "/worksheets/weekly/week-test")

      assert get_resp_header(conn, "etag") == [~s("etag-123")]
    end

    test "omits ETag response header when etag is nil", %{conn: conn, user: user} do
      :ets.insert(@table, {{"weekly", user.id, "week-test"}, "FAKEPDF", nil})

      conn = get(conn, "/worksheets/weekly/week-test")

      assert get_resp_header(conn, "etag") == []
    end
  end
end
