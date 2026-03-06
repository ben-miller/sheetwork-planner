defmodule Sheetwork.SlotAvailabilityTest do
  use ExUnit.Case, async: true

  alias Sheetwork.SlotAvailability

  describe "available_for_day?/2" do
    test "returns true when no filters configured" do
      assert SlotAvailability.available_for_day?(%{}, ["weekday", "class"])
      assert SlotAvailability.available_for_day?(%{"scope" => "day"}, [])
    end

    test "returns true when only_tags is empty" do
      cfg = %{"only_tags" => [], "except_tags" => []}
      assert SlotAvailability.available_for_day?(cfg, ["weekday"])
      assert SlotAvailability.available_for_day?(cfg, [])
    end

    test "only_tags: passes when day has at least one required tag" do
      cfg = %{"only_tags" => ["saturday"]}
      assert SlotAvailability.available_for_day?(cfg, ["saturday"])
      assert SlotAvailability.available_for_day?(cfg, ["saturday", "weekday"])
    end

    test "only_tags: fails when day has none of the required tags" do
      cfg = %{"only_tags" => ["saturday"]}
      refute SlotAvailability.available_for_day?(cfg, ["weekday"])
      refute SlotAvailability.available_for_day?(cfg, [])
    end

    test "only_tags: passes when day has any one of multiple required tags" do
      cfg = %{"only_tags" => ["class", "shibuya-day"]}
      assert SlotAvailability.available_for_day?(cfg, ["class"])
      assert SlotAvailability.available_for_day?(cfg, ["shibuya-day", "weekday"])
      refute SlotAvailability.available_for_day?(cfg, ["weekend"])
    end

    test "except_tags: fails when day has an excluded tag" do
      cfg = %{"except_tags" => ["night-out"]}
      refute SlotAvailability.available_for_day?(cfg, ["night-out"])
      refute SlotAvailability.available_for_day?(cfg, ["weekday", "night-out"])
    end

    test "except_tags: passes when day has none of the excluded tags" do
      cfg = %{"except_tags" => ["night-out"]}
      assert SlotAvailability.available_for_day?(cfg, ["weekday"])
      assert SlotAvailability.available_for_day?(cfg, [])
    end

    test "except_tags: fails if any excluded tag is present" do
      cfg = %{"except_tags" => ["night-out", "rest-day"]}
      refute SlotAvailability.available_for_day?(cfg, ["rest-day"])
      refute SlotAvailability.available_for_day?(cfg, ["night-out", "weekday"])
    end

    test "both filters: must pass only_tags AND not match except_tags" do
      cfg = %{"only_tags" => ["class"], "except_tags" => ["holiday"]}

      # has class, no holiday → pass
      assert SlotAvailability.available_for_day?(cfg, ["class", "weekday"])

      # has class but also holiday → fail
      refute SlotAvailability.available_for_day?(cfg, ["class", "holiday"])

      # no class → fail
      refute SlotAvailability.available_for_day?(cfg, ["weekday"])
    end

    test "accepts MapSet for day_tag_names" do
      cfg = %{"only_tags" => ["saturday"]}
      assert SlotAvailability.available_for_day?(cfg, MapSet.new(["saturday", "weekend"]))
      refute SlotAvailability.available_for_day?(cfg, MapSet.new(["weekday"]))
    end

    test "returns true for non-map slot_cfg" do
      assert SlotAvailability.available_for_day?(nil, ["weekday"])
    end
  end
end
