defmodule Sheetwork.Doc.Tags do
  @moduledoc """
  Tag-based conditional logic — Elixir port of tags.typ.

  Handles tag computation, insert expansion, and item filtering.
  These operations are the "business logic" layer that runs before
  passing a resolved doc to the Rust renderer.
  """

  @weekday_abbrevs ~w[mon tue wed thu fri sat sun]

  @doc """
  Compute the full tag set for a given date.

  Auto-tags: weekday abbreviation + "weekday" or "weekend".
  Custom tags: merged from `day_tags_config` keyed by abbreviation.
  Config values can be arrays (tag list) or dicts (`%{"tags" => [...], ...}`).
  """
  def compute_day_tags(%Date{} = date, day_tags_config) when is_map(day_tags_config) do
    dow = Date.day_of_week(date)
    abbrev = Enum.at(@weekday_abbrevs, dow - 1)
    is_weekend = dow >= 6

    base_tags = [abbrev, if(is_weekend, do: "weekend", else: "weekday")]

    custom_raw = Map.get(day_tags_config, abbrev, [])

    custom =
      case custom_raw do
        %{"tags" => t} -> List.wrap(t)
        list when is_list(list) -> list
        str when is_binary(str) -> [str]
        _ -> []
      end

    Enum.reduce(custom, base_tags, fn tag, acc ->
      if tag in acc, do: acc, else: acc ++ [tag]
    end)
  end

  @doc """
  Extract named insert lists for a given date from `day_tags_config`.

  Dict-form entries have "tags" plus named lists (e.g. "chores", "errands").
  Returns a map of name → value. Returns `%{}` for array-form or missing days.
  """
  def compute_day_inserts(%Date{} = date, day_tags_config) when is_map(day_tags_config) do
    dow = Date.day_of_week(date)
    abbrev = Enum.at(@weekday_abbrevs, dow - 1)
    raw = Map.get(day_tags_config, abbrev, [])

    case raw do
      map when is_map(map) -> Map.delete(map, "tags")
      _ -> %{}
    end
  end

  @doc """
  Expand insert markers in an items list using named insert lists.

  - Dict with `insert` but no `text` → flat splice (replaced by named list items)
    - If the named list has a `name` field, auto-generates a sub-list parent
  - Dict with both `text` and `insert` → sub-list (named list appended to children)
  - Recurses into nested `items` arrays
  - Missing/empty named list: flat markers removed; parent items keep text, no children
  - `default` on marker: used when named list is missing/empty (string or array)
  - `important: true` on marker forces all inserted items bold
  """
  def expand_inserts(items, inserts) when is_list(items) and is_map(inserts) do
    Enum.flat_map(items, &expand_item(&1, inserts))
  end

  defp expand_item(%{"insert" => name} = marker, inserts) do
    raw = Map.get(inserts, name, [])
    {fields, list} = unpack(raw)
    display_name = Map.get(fields, "name")
    force_important = Map.get(marker, "important") == true

    list = if force_important, do: mark_important(list), else: list

    default_val = Map.get(marker, "default")

    list =
      if list == [] and not is_nil(default_val) do
        val = if is_list(default_val), do: default_val, else: [default_val]
        if force_important, do: mark_important(val), else: val
      else
        list
      end

    cond do
      Map.has_key?(marker, "text") ->
        # Sub-list mode: named list appended to existing children
        new_item =
          marker
          |> Map.delete("insert")
          |> Map.delete("default")

        existing = Map.get(new_item, "items", [])

        new_item =
          if existing != [] or list != [],
            do: Map.put(new_item, "items", existing ++ list),
            else: new_item

        [new_item]

      not is_nil(display_name) ->
        # Named list with display name: auto-generate sub-list parent
        if list != [] do
          parent =
            fields
            |> Map.delete("name")
            |> Map.put("text", display_name)
            |> Map.put("items", list)

          parent = if force_important, do: Map.put(parent, "important", true), else: parent
          [parent]
        else
          []
        end

      true ->
        # Flat splice mode: replace marker with list items
        list
    end
  end

  defp expand_item(%{"items" => sub_items} = item, inserts) do
    [Map.put(item, "items", expand_inserts(sub_items, inserts))]
  end

  defp expand_item(item, _inserts), do: [item]

  @doc """
  Check whether an item matches a tag set.

  - Plain strings always match.
  - Dicts without `only`/`except` always match.
  - `only`: match if tags contains ANY of the listed tags.
  - `except`: match if tags contains NONE of the listed tags.
  - If both present, both conditions must be satisfied.
  """
  def matches_tags?(item, _tags) when is_binary(item), do: true
  def matches_tags?(item, _tags) when not is_map(item), do: true

  def matches_tags?(item, tags) when is_map(item) do
    has_only = Map.has_key?(item, "only")
    has_except = Map.has_key?(item, "except")

    if not has_only and not has_except do
      true
    else
      pass_only =
        if has_only do
          only_tags = item["only"] |> List.wrap()
          Enum.any?(only_tags, &(&1 in tags))
        else
          true
        end

      pass_except =
        if has_except do
          except_tags = item["except"] |> List.wrap()
          not Enum.any?(except_tags, &(&1 in tags))
        else
          true
        end

      pass_only and pass_except
    end
  end

  @doc """
  Filter a list of items by tag matching. Recurses into nested `items`.
  """
  def filter_items(items, tags) when is_list(items) do
    items
    |> Enum.filter(&matches_tags?(&1, tags))
    |> Enum.map(fn
      %{"items" => sub_items} = item ->
        Map.put(item, "items", filter_items(sub_items, tags))

      item ->
        item
    end)
  end

  @doc """
  Filter a section's items by tag matching.
  For flow layout, items are raw checklist items filtered directly.
  For grid layout, items are component specs whose inner `items` are also filtered.
  """
  def filter_section(%{"layout" => "flow"} = section, tags) do
    Map.update(section, "items", [], &filter_items(&1, tags))
  end

  def filter_section(section, tags) when is_map(section) do
    new_items =
      section
      |> Map.get("items", [])
      |> Enum.filter(&matches_tags?(&1, tags))
      |> Enum.map(fn
        %{"items" => sub_items} = item ->
          Map.put(item, "items", filter_items(sub_items, tags))

        item ->
          item
      end)

    Map.put(section, "items", new_items)
  end

  # ── Private helpers ──────────────────────────────────────────────────────────

  # Unpack a named list value: returns {extra_fields, items_array}.
  # Named lists can be plain arrays or dicts with "name", "items", and extra fields.
  defp unpack(raw) when is_map(raw) do
    items = Map.get(raw, "items", [])
    fields = Map.delete(raw, "items")
    {fields, items}
  end

  defp unpack(raw) when is_list(raw), do: {%{}, raw}
  defp unpack(_), do: {%{}, []}

  # Apply important: true to all items in a list (promotes strings to dicts).
  defp mark_important(list) do
    Enum.map(list, fn
      text when is_binary(text) -> %{"text" => text, "important" => true}
      %{} = item -> Map.put(item, "important", true)
      other -> other
    end)
  end
end
