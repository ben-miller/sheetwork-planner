defmodule Sheetwork.Schema.WeekSlotItem do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.WeekSlot

  schema "week_slot_items" do
    field :position, :integer
    field :text, :string
    field :short_name, :string
    field :tags, {:array, :map}, default: []

    belongs_to :week_slot, WeekSlot

    timestamps(type: :utc_datetime)
  end

  def changeset(item, attrs) do
    item
    |> cast(attrs, [:position, :text, :short_name, :tags, :week_slot_id])
    |> validate_required([:position])
    |> foreign_key_constraint(:week_slot_id)
  end
end
