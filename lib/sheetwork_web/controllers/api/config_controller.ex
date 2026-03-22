defmodule SheetworkWeb.Api.ConfigController do
  use SheetworkWeb, :controller

  import Ecto.Query

  alias Sheetwork.Repo
  alias Sheetwork.Schema.{DefaultDayTag, DefaultQuote, Tag, SlotTrack}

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

  def slot_tracks(conn, _params) do
    tracks = Repo.all(from st in SlotTrack, order_by: st.name)
    json(conn, %{slot_tracks: Enum.map(tracks, fn st ->
      %{id: st.id, name: st.name, display_name: st.display_name, scope: st.scope}
    end)})
  end

  # GET /api/slot-registry
  # Returns all slot_tracks as {name => {label, scope, offers, tags, target, important}}.
  def show_slot_registry(conn, _params) do
    tracks = Repo.all(from st in SlotTrack, order_by: st.name)
    registry = Map.new(tracks, fn st ->
      entry = %{
        label:     st.display_name,
        scope:     st.scope,
        offers:    st.offers || [],
        tags:      st.tags || [],
        important: st.important || false
      }
      entry = if st.target, do: Map.put(entry, :target, st.target), else: entry
      {st.name, entry}
    end)
    json(conn, %{slot_registry: registry})
  end

  # PUT /api/slot-registry
  # Accepts {slot_registry: {name => {label, scope, offers, tags, target, important}}}.
  def update_slot_registry(conn, %{"slot_registry" => data}) when is_map(data) do
    Repo.transaction(fn ->
      Enum.each(data, fn {name, cfg} ->
        updates =
          [
            display_name: cfg["label"],
            scope:        cfg["scope"],
            offers:       cfg["offers"],
            tags:         cfg["tags"],
            target:       cfg["target"],
            important:    cfg["important"]
          ]
          |> Enum.reject(fn {_, v} -> is_nil(v) end)

        if updates != [] do
          Repo.update_all(from(st in SlotTrack, where: st.name == ^name), set: updates)
        end
      end)
    end)
    json(conn, %{ok: true})
  end

  # GET /api/default-slot-targets
  # Returns {default_slot_targets: {name => {tags, target, important}}} — built from slot_tracks.
  def show_default_slot_targets(conn, _params) do
    tracks = Repo.all(from st in SlotTrack, order_by: st.name)
    targets = Map.new(tracks, fn st ->
      entry = %{tags: st.tags || [], important: st.important || false}
      entry = if st.target, do: Map.put(entry, :target, st.target), else: entry
      {st.name, entry}
    end)
    json(conn, %{default_slot_targets: targets})
  end

  # PUT /api/default-slot-targets
  # Accepts {default_slot_targets: {name => {tags, target, important}}} and updates slot_tracks.
  def update_default_slot_targets(conn, %{"default_slot_targets" => data}) when is_map(data) do
    Repo.transaction(fn ->
      Enum.each(data, fn {name, cfg} ->
        updates =
          [tags: cfg["tags"], target: cfg["target"], important: cfg["important"]]
          |> Enum.reject(fn {_, v} -> is_nil(v) end)

        if updates != [] do
          Repo.update_all(from(st in SlotTrack, where: st.name == ^name), set: updates)
        end
      end)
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
