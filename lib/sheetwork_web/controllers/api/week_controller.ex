defmodule SheetworkWeb.Api.WeekController do
  use SheetworkWeb, :controller

  import Ecto.Query

  alias Sheetwork.Repo
  alias Sheetwork.Schema.Week
  alias SheetworkWeb.WeekSerializer

  def index(conn, _params) do
    weeks =
      Repo.all(from w in Week, order_by: [desc: w.start_date])
      |> Enum.map(&%{start_date: Date.to_iso8601(&1.start_date), end_date: Date.to_iso8601(&1.end_date)})

    json(conn, %{weeks: weeks})
  end

  def current(conn, _params) do
    today = Date.utc_today()

    case Repo.one(
           from w in Week,
             where: w.start_date <= ^today and w.end_date >= ^today,
             limit: 1
         ) do
      nil ->
        conn |> put_status(404) |> json(%{error: "No current week found"})

      week ->
        show(conn, %{"start_date" => Date.to_iso8601(week.start_date)})
    end
  end

  def create(conn, %{"start_date" => start_date_str}) do
    with {:ok, start_date} <- Date.from_iso8601(start_date_str),
         :ok <- check_not_exists(start_date),
         {:ok, week} <- Sheetwork.WeekFactory.create(start_date) do
      Task.start(fn -> render_week_pdf(week) end)
      json(conn, %{week: %{start_date: Date.to_iso8601(week.start_date), end_date: Date.to_iso8601(week.end_date)}})
    else
      {:error, :not_a_monday} -> conn |> put_status(422) |> json(%{error: "start_date must be a Monday"})
      {:error, :already_exists} -> conn |> put_status(409) |> json(%{error: "Week already exists"})
      {:error, :invalid_format} -> conn |> put_status(400) |> json(%{error: "Invalid date format"})
      {:error, reason} ->
        require Logger
        Logger.error("WeekFactory.create failed: #{inspect(reason)}")
        conn |> put_status(500) |> json(%{error: "Failed to create week"})
    end
  end

  defp check_not_exists(start_date) do
    if Repo.get_by(Week, start_date: start_date), do: {:error, :already_exists}, else: :ok
  end

  defp render_week_pdf(%Week{id: week_id, start_date: start_date}) do
    name = "week-#{Date.to_iso8601(start_date)}"
    week = WeekSerializer.load_week_by_id(week_id)
    doc = Sheetwork.Doc.Builder.from_week(week)
    Sheetwork.PdfWorker.render("weekly", name, doc)
  rescue
    e ->
      require Logger
      Logger.error("[WeekController] PDF pre-render failed: #{Exception.message(e)}")
  end

  def show_slot_targets(conn, %{"start_date" => start_date_str}) do
    with {:ok, date} <- Date.from_iso8601(start_date_str),
         %Week{} = week <- Repo.get_by(Week, start_date: date) do
      targets = get_in(week.config, ["slot_targets"]) || %{}
      json(conn, %{slot_targets: targets})
    else
      nil -> conn |> put_status(404) |> json(%{error: "Week not found"})
      _ -> conn |> put_status(400) |> json(%{error: "Invalid date format"})
    end
  end

  def update_slot_targets(conn, %{"start_date" => start_date_str, "slot_targets" => targets}) do
    with {:ok, date} <- Date.from_iso8601(start_date_str),
         %Week{} = week <- Repo.get_by(Week, start_date: date) do
      new_config =
        if targets == %{} do
          Map.delete(week.config || %{}, "slot_targets")
        else
          Map.put(week.config || %{}, "slot_targets", targets)
        end

      week
      |> Ecto.Changeset.change(config: new_config)
      |> Repo.update!()

      Phoenix.PubSub.broadcast(Sheetwork.PubSub, "worksheets:changed", %{path: start_date_str})
      json(conn, %{ok: true})
    else
      nil -> conn |> put_status(404) |> json(%{error: "Week not found"})
      _ -> conn |> put_status(400) |> json(%{error: "Invalid date format"})
    end
  end

  def update_quote(conn, %{"start_date" => start_date_str, "text" => text} = params) do
    author = Map.get(params, "author")
    with {:ok, date} <- Date.from_iso8601(start_date_str),
         %Week{} = week <- Repo.get_by(Week, start_date: date) do
      new_meta =
        if text && text != "" do
          Map.put(week.meta || %{}, "quote", %{"text" => text, "author" => author})
        else
          Map.delete(week.meta || %{}, "quote")
        end
      week |> Ecto.Changeset.change(meta: new_meta) |> Repo.update!()
      Phoenix.PubSub.broadcast(Sheetwork.PubSub, "worksheets:changed", %{path: start_date_str})
      json(conn, %{ok: true})
    else
      nil -> conn |> put_status(404) |> json(%{error: "Week not found"})
      _ -> conn |> put_status(400) |> json(%{error: "Invalid date"})
    end
  end

  def show(conn, %{"start_date" => start_date_str}) do
    week = WeekSerializer.load_week(start_date_str)
    json(conn, %{week: WeekSerializer.week_json(week)})
  rescue
    Ecto.NoResultsError -> conn |> put_status(404) |> json(%{error: "Week not found"})
    ArgumentError -> conn |> put_status(400) |> json(%{error: "Invalid date format"})
  end
end
