defmodule SheetworkWeb.Api.WeekController do
  use SheetworkWeb, :controller

  alias Sheetwork.Repo
  alias Sheetwork.Schema.Week
  alias SheetworkWeb.WeekSerializer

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
    with {:ok, date} <- Date.from_iso8601(start_date_str) do
      week = resolve_week(date)
      json(conn, %{week: WeekSerializer.week_json(week)})
    else
      {:error, _} -> conn |> put_status(400) |> json(%{error: "Invalid date format"})
    end
  end

  # Materialize any week on first access (past, present, or future).
  # Falls back to a virtual struct only if the date is not a Monday.
  defp resolve_week(%Date{} = date) do
    case Repo.get_by(Week, start_date: date) do
      %Week{} ->
        WeekSerializer.load_week(date)

      nil ->
        with {:ok, _} <- Sheetwork.WeekFactory.create(date) do
          WeekSerializer.load_week(date)
        else
          _ -> Sheetwork.WeekFactory.virtual_week(date)
        end
    end
  end
end
