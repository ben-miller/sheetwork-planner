defmodule SheetworkWeb.Api.ConfigController do
  use SheetworkWeb, :controller

  import Ecto.Query

  alias Sheetwork.Repo
  alias Sheetwork.Schema.{DefaultDayTag, DefaultQuote, Tag}

  def show(conn, _params) do
    rows = Repo.all(from d in DefaultDayTag, order_by: [d.day_of_week, d.tag_name])
    grouped =
      rows
      |> Enum.group_by(& &1.day_of_week, & &1.tag_name)
      |> Map.new(fn {k, v} -> {Integer.to_string(k), v} end)

    json(conn, %{default_day_tags: grouped})
  end

  def show_quote(conn, _params) do
    q = Repo.one(DefaultQuote) || %DefaultQuote{}
    json(conn, %{default_quote: %{text: q.text, author: q.author}})
  end

  def update_quote(conn, %{"text" => text} = params) do
    author = Map.get(params, "author")
    Repo.transaction(fn ->
      Repo.delete_all(DefaultQuote)
      Repo.insert!(%DefaultQuote{text: text, author: author})
    end)
    json(conn, %{ok: true})
  end

  def tags(conn, _params) do
    names = Repo.all(from t in Tag, order_by: t.name, select: t.name)
    json(conn, %{tags: names})
  end

  def update(conn, %{"default_day_tags" => incoming}) do
    rows =
      Enum.flat_map(incoming, fn {dow_str, tags} ->
        dow = String.to_integer(dow_str)
        Enum.map(tags, &%{day_of_week: dow, tag_name: &1})
      end)

    Repo.transaction(fn ->
      Repo.delete_all(DefaultDayTag)
      if rows != [], do: Repo.insert_all(DefaultDayTag, rows)
    end)

    json(conn, %{ok: true})
  end
end
