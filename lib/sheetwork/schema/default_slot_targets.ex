defmodule Sheetwork.Schema.DefaultSlotTargets do
  use Ecto.Schema

  @primary_key false
  schema "default_slot_targets" do
    field :data, :map
  end
end
