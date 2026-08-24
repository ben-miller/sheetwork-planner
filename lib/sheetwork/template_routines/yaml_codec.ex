defmodule Sheetwork.TemplateRoutines.YamlCodec do
  @moduledoc """
  Serializes a routine/hint_block Task (with preloaded children) to a YAML
  string, and parses a YAML string back into a data map for TemplateRoutineController.
  """

  alias Sheetwork.Schema.Task

  @doc """
  Serialize a Task (kind: :routine or :hint_block) with preloaded children
  to a YAML string matching the weekly.yml routines: format.
  """
  def serialize(%Task{kind: :separator} = task) do
    "separator: #{encode_scalar(task.text)}\n"
  end

  def serialize(%Task{kind: :delimiter} = task) do
    lines =
      []
      |> put("separator", task.text)
      |> put_list_if_nonempty("only", task.only_tags)
      |> put_list_if_nonempty("except", task.except_tags)
    Enum.join(lines, "\n") <> "\n"
  end

  def serialize(%Task{} = task) do
    children = safe_children(task.children) |> Enum.sort_by(& &1.order_key)
    lines = encode_routine(task, children)
    Enum.join(lines, "\n") <> "\n"
  end

  @doc """
  Serialize a Core Habits task to the weekly.yml core_habits: format.
  """
  def serialize_core_habits(%Task{} = task) do
    children = safe_children(task.children) |> Enum.sort_by(& &1.order_key)
    item_lines = Enum.flat_map(children, &encode_item(&1, "  "))
    lines = ["core_habits:"] ++ item_lines
    Enum.join(lines, "\n") <> "\n"
  end

  @doc """
  Parse a YAML string into a data map.
  Returns {:ok, map} or {:error, reason}.
  """
  def parse(yaml_string) do
    case YamlElixir.read_from_string(yaml_string) do
      {:ok, map} when is_map(map) -> {:ok, map}
      {:ok, _} -> {:error, "Expected a YAML mapping at the top level"}
      {:error, reason} -> {:error, reason}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  @doc """
  Parse a whole-structure YAML string (a top-level list of routine/hint_block/
  separator/core_habits blocks) into a list of data maps.
  Returns {:ok, [map]} or {:error, reason}.
  """
  def parse_list(yaml_string) do
    case YamlElixir.read_from_string(yaml_string) do
      {:ok, list} when is_list(list) ->
        if Enum.all?(list, &is_map/1) do
          {:ok, list}
        else
          {:error, "Expected a list of mappings at the top level"}
        end

      {:ok, _} ->
        {:error, "Expected a YAML list at the top level"}

      {:error, reason} ->
        {:error, reason}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  @doc """
  Serialize a Task as one entry of a whole-structure YAML list (each line
  indented and prefixed as a "- " list item).
  """
  def serialize_list_item(%Task{} = task) do
    [first | rest] = serialize(task) |> String.trim_trailing("\n") |> String.split("\n")
    indented_rest = Enum.map(rest, &("  " <> &1))
    Enum.join(["- " <> first | indented_rest], "\n")
  end

  # ── Serialization ─────────────────────────────────────────────────────────

  defp encode_routine(%Task{kind: :routine} = task, children) do
    item_lines = Enum.flat_map(children, &encode_item(&1, "  "))

    []
    |> put("routine", task.text)
    |> put_list_if_nonempty("only", task.only_tags)
    |> put_list_if_nonempty("except", task.except_tags)
    |> then(fn acc -> if task.col_num, do: acc ++ ["column: #{task.col_num}"], else: acc end)
    |> then(fn acc -> if task.highlight, do: acc ++ ["highlight: true"], else: acc end)
    |> then(fn acc -> if task.important, do: acc ++ ["important: true"], else: acc end)
    |> then(fn acc ->
      if item_lines == [] do
        acc
      else
        acc ++ ["items:"] ++ item_lines
      end
    end)
  end

  defp encode_routine(%Task{kind: :hint_block} = task, children) do
    sep = Enum.find(children, &(&1.kind == :separator))
    hint_lines = children |> Enum.filter(&(&1.kind == :hint)) |> Enum.flat_map(&encode_hint(&1, "  "))

    []
    |> put("hint_block", task.text)
    |> put_list_if_nonempty("only", task.only_tags)
    |> put_list_if_nonempty("except", task.except_tags)
    |> then(fn acc -> if sep, do: acc ++ ["separator: #{encode_scalar(sep.text)}"], else: acc end)
    |> then(fn acc -> acc ++ ["hints:"] ++ hint_lines end)
  end

  defp encode_item(%Task{kind: :separator, text: nil}, indent) do
    ["#{indent}- \"---\""]
  end

  defp encode_item(%Task{kind: :separator, text: text}, indent) do
    ["#{indent}- separator: #{encode_scalar(text)}"]
  end

  defp encode_item(%Task{kind: :spacer}, indent) do
    ["#{indent}- \"___\""]
  end

  defp encode_item(%Task{kind: :slot} = task, indent) do
    # slot_track.name is the DB-backed name; slot_name is the virtual field (from YAML parse).
    name = case task.slot_track do
      %Sheetwork.Schema.SlotTrack{name: n} when is_binary(n) -> n
      _ -> task.slot_name || ""
    end
    only = task.only_tags || []
    except = task.except_tags || []
    base = ["#{indent}- insert: #{name}"]
    base = if task.important, do: base ++ ["#{indent}  important: true"], else: base
    base = if only != [], do: base ++ ["#{indent}  only: #{encode_string_list(only)}"], else: base
    base = if except != [], do: base ++ ["#{indent}  except: #{encode_string_list(except)}"], else: base
    base
  end

  defp encode_item(%Task{kind: :hint} = task, indent) do
    ["#{indent}- #{encode_scalar(task.text)}"]
  end

  defp encode_item(%Task{kind: :item} = task, indent) do
    children = safe_children(task.children) |> Enum.sort_by(& &1.order_key)
    flags = item_flags(task)
    only = task.only_tags || []
    except = task.except_tags || []
    has_children = children != []

    if flags == [] and not has_children and only == [] and except == [] do
      ["#{indent}- #{encode_scalar(task.text)}"]
    else
      first = "#{indent}- text: #{encode_scalar(task.text)}"
      flag_lines = Enum.map(flags, fn {k, v} -> "#{indent}  #{k}: #{v}" end)
      only_lines = if only != [], do: ["#{indent}  only: #{encode_string_list(only)}"], else: []
      except_lines = if except != [], do: ["#{indent}  except: #{encode_string_list(except)}"], else: []

      child_lines =
        if has_children do
          sub = Enum.flat_map(children, &encode_item(&1, indent <> "    "))
          ["#{indent}  items:"] ++ sub
        else
          []
        end

      [first] ++ flag_lines ++ only_lines ++ except_lines ++ child_lines
    end
  end

  defp encode_hint(%Task{kind: :hint} = task, indent) do
    only = task.only_tags || []
    except = task.except_tags || []

    if only == [] and except == [] do
      ["#{indent}- #{encode_scalar(task.text)}"]
    else
      first = "#{indent}- text: #{encode_scalar(task.text)}"
      only_lines = if only != [], do: ["#{indent}  only: #{encode_string_list(only)}"], else: []
      except_lines = if except != [], do: ["#{indent}  except: #{encode_string_list(except)}"], else: []
      [first] ++ only_lines ++ except_lines
    end
  end

  defp item_flags(%Task{} = task) do
    []
    |> maybe_flag("important", task.important)
    |> maybe_flag("appointment", task.appointment)
    |> maybe_flag("core_task", task.core_task)
    |> maybe_flag("highlight", task.highlight)
    |> maybe_flag("hide_when_empty", task.hide_when_empty)
  end

  defp maybe_flag(acc, _k, false), do: acc
  defp maybe_flag(acc, _k, nil), do: acc
  defp maybe_flag(acc, k, true), do: acc ++ [{k, "true"}]

  defp put(lines, key, value), do: lines ++ ["#{key}: #{encode_scalar(value)}"]

  defp put_list_if_nonempty(lines, _key, []), do: lines
  defp put_list_if_nonempty(lines, key, list), do: lines ++ ["#{key}: #{encode_string_list(list)}"]

  defp encode_string_list([]), do: "[]"
  defp encode_string_list(items), do: "[#{Enum.join(items, ", ")}]"

  defp encode_scalar(nil), do: ""
  defp encode_scalar(true), do: "true"
  defp encode_scalar(false), do: "false"

  defp encode_scalar(s) when is_binary(s) do
    if needs_quoting?(s) do
      "\"#{String.replace(s, "\"", "\\\"")}\""
    else
      s
    end
  end

  @special_chars ~w(: # [ ] { } , & * ? | < > = ! % @ ` ' ")
  @reserved_words ~w(true false null yes no on off)

  defp safe_children(list) when is_list(list), do: list
  defp safe_children(_), do: []

  defp needs_quoting?(s) do
    String.contains?(s, @special_chars)
    or s in @reserved_words
    or String.match?(s, ~r/^\s|\s$/)
    or String.contains?(s, "\n")
  end
end
