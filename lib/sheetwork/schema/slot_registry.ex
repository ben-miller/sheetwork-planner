defmodule Sheetwork.Schema.SlotRegistry do
  use Ecto.Schema

  @primary_key false
  schema "slot_registry" do
    field :data, :map
  end
end
