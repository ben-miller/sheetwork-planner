defmodule SheetworkWeb.Api.ConfigController do
  use SheetworkWeb, :controller

  import Ecto.Query

  alias Sheetwork.Repo
  alias Sheetwork.Schema.{DefaultDayTag, DefaultQuote, Tag, SlotRegistry, DefaultSlotTargets}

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

  def show_slot_registry(conn, _params) do
    row = Repo.one(SlotRegistry) || %SlotRegistry{data: %{}}
    json(conn, %{slot_registry: row.data})
  end

  def update_slot_registry(conn, %{"slot_registry" => data}) do
    Repo.transaction(fn ->
      Repo.delete_all(SlotRegistry)
      Repo.insert!(%SlotRegistry{data: data})
    end)
    json(conn, %{ok: true})
  end

  def show_default_slot_targets(conn, _params) do
    row = Repo.one(DefaultSlotTargets) || %DefaultSlotTargets{data: %{}}
    json(conn, %{default_slot_targets: row.data})
  end

  def update_default_slot_targets(conn, %{"default_slot_targets" => data}) do
    Repo.transaction(fn ->
      Repo.delete_all(DefaultSlotTargets)
      Repo.insert!(%DefaultSlotTargets{data: data})
    end)
    json(conn, %{ok: true})
  end

  @implicit_tags %{
    1 => ~w[mon weekday],
    2 => ~w[tue weekday],
    3 => ~w[wed weekday],
    4 => ~w[thu weekday],
    5 => ~w[fri weekday],
    6 => ~w[sat weekend],
    7 => ~w[sun weekend]
  }

  def update(conn, %{"default_day_tags" => incoming}) do
    rows =
      Enum.flat_map(incoming, fn {dow_str, tags} ->
        dow = String.to_integer(dow_str)
        implicit = Map.get(@implicit_tags, dow, [])
        Enum.reject(tags, &(&1 in implicit))
        |> Enum.map(&%{day_of_week: dow, tag_name: &1})
      end)

    Repo.transaction(fn ->
      Repo.delete_all(DefaultDayTag)
      if rows != [], do: Repo.insert_all(DefaultDayTag, rows)
    end)

    json(conn, %{ok: true})
  end
end
