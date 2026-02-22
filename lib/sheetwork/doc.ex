defmodule Sheetwork.Doc do
  @moduledoc """
  A resolved worksheet document, ready for rendering.

  All business logic (tag filtering, insert expansion, base merging,
  date generation) has been applied. `data` is a plain map ready to
  serialize to JSON and pass to the Rust NIF.
  """

  @type template :: String.t()
  @type t :: %__MODULE__{template: template(), data: map()}

  defstruct [:template, :data]

  @doc """
  Serialize the doc to a JSON string for the Rust NIF.
  Converts any residual Date/DateTime structs to ISO 8601 strings.
  """
  def to_json(%__MODULE__{data: data}) do
    data
    |> normalize_for_json()
    |> Jason.encode!()
  end

  # Recursively convert types that Jason can't encode natively.
  defp normalize_for_json(map) when is_map(map) and not is_struct(map) do
    Map.new(map, fn {k, v} -> {k, normalize_for_json(v)} end)
  end

  defp normalize_for_json(list) when is_list(list) do
    Enum.map(list, &normalize_for_json/1)
  end

  defp normalize_for_json(%Date{} = date), do: Date.to_iso8601(date)
  defp normalize_for_json(%DateTime{} = dt), do: DateTime.to_iso8601(dt)
  defp normalize_for_json(%NaiveDateTime{} = dt), do: NaiveDateTime.to_iso8601(dt)
  defp normalize_for_json(other), do: other
end
