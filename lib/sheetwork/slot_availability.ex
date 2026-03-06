defmodule Sheetwork.SlotAvailability do
  @moduledoc """
  Determines whether a slot_type (from week.config["slot_types"]) is available
  for a given day based on only_tags / except_tags in the slot config.

  Day-scoped slot types can declare:
    only_tags: [list]   — slot is available only on days that have at least one of these tags
    except_tags: [list] — slot is excluded on days that have any of these tags

  Week-scoped slots ignore this filter (they are not day-specific).
  """

  @doc """
  Returns true if the slot config is available for a day with the given tag names.

  `slot_cfg` is the map from `week.config["slot_types"][name]`.
  `day_tag_names` is a list or MapSet of tag name strings for the day.
  """
  def available_for_day?(slot_cfg, day_tag_names) when is_map(slot_cfg) do
    only  = Map.get(slot_cfg, "only_tags", [])
    excpt = Map.get(slot_cfg, "except_tags", [])
    tags  = MapSet.new(day_tag_names)

    pass_only =
      only == [] or Enum.any?(only, &MapSet.member?(tags, &1))

    pass_except =
      not Enum.any?(excpt, &MapSet.member?(tags, &1))

    pass_only and pass_except
  end

  def available_for_day?(_slot_cfg, _day_tag_names), do: true
end
