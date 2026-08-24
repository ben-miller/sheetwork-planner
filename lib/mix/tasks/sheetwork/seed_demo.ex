defmodule Mix.Tasks.Sheetwork.SeedDemo do
  use Mix.Task

  @shortdoc "Copies real historical data into sheetwork_demo for the public demo"

  @moduledoc """
  Copies a handful of real weeks (plus the routine template, slot tracks, and
  context tags they depend on) from sheetwork_dev into a separate
  sheetwork_demo database, under a synthetic demo user rather than the real
  account. Cached PDF bytes are dropped so the demo re-renders fresh.

  sheetwork_demo must already exist with the current schema — see
  `docs/architecture.md` or just:

      pg_dump --schema-only sheetwork_dev | psql sheetwork_demo

  Usage:

      mix sheetwork.seed_demo                       # 3 most recent real weeks
      mix sheetwork.seed_demo --weeks 6
      mix sheetwork.seed_demo --source-email you@example.com

  Real dates are copied as-is — this does not shift dates to look "current".
  Re-running wipes and re-copies the demo user's data, so it's safe to run
  repeatedly as you make privacy edits to the source data and want to see
  them reflected.
  """

  @source_db "sheetwork_dev"
  @target_db "sheetwork_demo"
  @demo_email "demo@sheetwork.local"

  @impl Mix.Task
  def run(args) do
    {opts, _, _} =
      OptionParser.parse(args, strict: [weeks: :integer, source_email: :string])

    weeks_count = opts[:weeks] || 3
    source_email = opts[:source_email] || "benmiller179@gmail.com"

    Application.ensure_all_started(:postgrex)

    {:ok, src} = Postgrex.start_link(database: @source_db, username: db_user())
    {:ok, tgt} = Postgrex.start_link(database: @target_db, username: db_user())

    user_id = fetch_id!(src, "SELECT id FROM users WHERE email = $1", [source_email])

    # Cleanup relies on real FK cascades, so it must run before triggers
    # (including cascade actions) get disabled below.
    demo_user_id = reset_demo_user!(tgt)

    Postgrex.query!(tgt, "SET session_replication_role = replica", [])

    copy_rows(src, tgt, "context_tags", "TRUE", [], on_conflict: "id")

    copy_rows(src, tgt, "slot_tracks", "user_id = $1", [user_id], override: %{"user_id" => demo_user_id})

    copy_routine_template(src, tgt, user_id, demo_user_id)

    week_ids =
      fetch_ids(src, "SELECT id FROM weeks WHERE user_id = $1 ORDER BY start_date DESC LIMIT $2", [
        user_id,
        weeks_count
      ])

    copy_rows(src, tgt, "weeks", "id = ANY($1)", [week_ids],
      override: %{"user_id" => demo_user_id, "pdf_bytes" => nil, "pdf_cached_at" => nil}
    )

    day_ids = fetch_ids(src, "SELECT id FROM days WHERE week_id = ANY($1)", [week_ids])

    copy_rows(src, tgt, "days", "id = ANY($1)", [day_ids])

    # day_tags/day_inbox containers don't set containers.day_id — the
    # relationship only exists in the other direction, via
    # days.day_tags_container_id/day_inbox_container_id. Only "insertion"
    # containers actually populate containers.day_id.
    container_ids =
      fetch_ids(
        src,
        """
        SELECT id FROM containers WHERE day_id = ANY($1) OR week_id = ANY($2)
        UNION
        SELECT day_tags_container_id FROM days WHERE id = ANY($1)
        UNION
        SELECT day_inbox_container_id FROM days WHERE id = ANY($1)
        """,
        [day_ids, week_ids]
      )

    copy_rows(src, tgt, "containers", "id = ANY($1)", [container_ids])
    copy_rows(src, tgt, "tasks", "container_id = ANY($1)", [container_ids])
    copy_rows(src, tgt, "day_context_tags", "day_id = ANY($1)", [day_ids])

    Postgrex.query!(tgt, "SET session_replication_role = DEFAULT", [])

    reset_sequences(tgt)

    Mix.shell().info(
      "Seeded #{@target_db}: #{length(week_ids)} week(s) from #{source_email} as #{@demo_email}"
    )
  end

  defp db_user, do: System.get_env("USER")

  defp reset_demo_user!(tgt) do
    # days -> containers (day_tags/day_inbox) is ON DELETE RESTRICT, so those
    # containers can only be deleted *after* the days referencing them are
    # gone — but their ids have to be captured *before* deleting the days.
    day_container_ids =
      fetch_ids(
        tgt,
        """
        SELECT d.day_tags_container_id FROM days d
        JOIN weeks w ON w.id = d.week_id
        JOIN users u ON u.id = w.user_id
        WHERE u.email = $1
        UNION
        SELECT d.day_inbox_container_id FROM days d
        JOIN weeks w ON w.id = d.week_id
        JOIN users u ON u.id = w.user_id
        WHERE u.email = $1
        """,
        [@demo_email]
      )

    # slot_tracks -> containers is ON DELETE RESTRICT too, so any container
    # still pointing at a demo slot_track would block the slot_tracks
    # cascade below.
    Postgrex.query!(
      tgt,
      """
      DELETE FROM containers WHERE slot_track_id IN (
        SELECT st.id FROM slot_tracks st
        JOIN users u ON u.id = st.user_id
        WHERE u.email = $1
      )
      """,
      [@demo_email]
    )

    # routine_template -> container is CASCADE in the direction "container
    # deleted => template row deleted", not the reverse, so it's left behind
    # by the user delete below unless removed explicitly.
    Postgrex.query!(
      tgt,
      """
      DELETE FROM containers WHERE id IN (
        SELECT rt.container_id FROM routine_template rt
        JOIN users u ON u.id = rt.user_id
        WHERE u.email = $1
      )
      """,
      [@demo_email]
    )

    # Cascades away weeks -> days + week-owned containers -> tasks, and
    # slot_tracks/routine_template (now unblocked by the deletes above).
    Postgrex.query!(tgt, "DELETE FROM users WHERE email = $1", [@demo_email])

    # Days are gone now, so the day_tags/day_inbox containers captured
    # earlier are finally safe to remove (cascades their tasks too).
    if day_container_ids != [] do
      Postgrex.query!(tgt, "DELETE FROM containers WHERE id = ANY($1)", [day_container_ids])
    end

    %Postgrex.Result{rows: [[id]]} =
      Postgrex.query!(
        tgt,
        "INSERT INTO users (email, confirmed_at, inserted_at, updated_at) VALUES ($1, now(), now(), now()) RETURNING id",
        [@demo_email]
      )

    id
  end

  defp copy_routine_template(src, tgt, user_id, demo_user_id) do
    [container_id] =
      fetch_row!(src, "SELECT container_id FROM routine_template WHERE user_id = $1", [user_id])

    copy_rows(src, tgt, "containers", "id = $1", [container_id])
    copy_rows(src, tgt, "tasks", "container_id = $1", [container_id])

    copy_rows(src, tgt, "routine_template", "user_id = $1", [user_id],
      override: %{"user_id" => demo_user_id}
    )
  end

  # Generic: select rows matching a WHERE clause from src, insert them
  # verbatim into tgt (same column set, same values, minus any overrides).
  # session_replication_role=replica means insert order doesn't need to
  # respect FK dependencies (including the days<->containers cycle, and
  # tasks.parent_id self-references).
  defp copy_rows(src, tgt, table, where_sql, params, opts \\ []) do
    override = Keyword.get(opts, :override, %{})
    on_conflict = Keyword.get(opts, :on_conflict)

    %Postgrex.Result{columns: cols, rows: rows} =
      Postgrex.query!(src, "SELECT * FROM #{table} WHERE #{where_sql}", params)

    Enum.each(rows, fn row ->
      record = cols |> Enum.zip(row) |> Map.new() |> Map.merge(override)
      insert_row(tgt, table, record, on_conflict)
    end)
  end

  defp insert_row(tgt, table, record, on_conflict) do
    {cols, vals} = record |> Enum.to_list() |> Enum.unzip()
    placeholders = 1..length(cols) |> Enum.map_join(", ", &"$#{&1}")
    col_list = Enum.map_join(cols, ", ", &~s("#{&1}"))

    conflict_clause =
      if on_conflict, do: " ON CONFLICT (#{on_conflict}) DO NOTHING", else: ""

    sql = "INSERT INTO #{table} (#{col_list}) VALUES (#{placeholders})#{conflict_clause}"
    Postgrex.query!(tgt, sql, vals)
  end

  defp fetch_ids(conn, sql, params) do
    %Postgrex.Result{rows: rows} = Postgrex.query!(conn, sql, params)
    Enum.map(rows, fn [id] -> id end)
  end

  defp fetch_id!(conn, sql, params) do
    case fetch_ids(conn, sql, params) do
      [id] -> id
      [] -> Mix.raise("no row found for: #{sql} #{inspect(params)}")
      _ -> Mix.raise("expected exactly one row for: #{sql} #{inspect(params)}")
    end
  end

  defp fetch_row!(conn, sql, params) do
    %Postgrex.Result{rows: [row]} = Postgrex.query!(conn, sql, params)
    row
  end

  @sequenced_tables ~w(context_tags slot_tracks routine_template weeks days containers tasks)

  defp reset_sequences(tgt) do
    Enum.each(@sequenced_tables, fn table ->
      Postgrex.query!(
        tgt,
        "SELECT setval(pg_get_serial_sequence('#{table}', 'id'), COALESCE((SELECT MAX(id) FROM #{table}), 1))",
        []
      )
    end)
  end
end
