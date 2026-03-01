defmodule Sheetwork.Schema.WeekSlot do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.{Week, WeekSlotItem}

  schema "week_slots" do
    field :slot_type, :string
    field :position, :integer

    belongs_to :week, Week
    has_many :items, WeekSlotItem, foreign_key: :week_slot_id

    timestamps(type: :utc_datetime)
  end

  def changeset(slot, attrs) do
    slot
    |> cast(attrs, [:slot_type, :position, :week_id])
    |> validate_required([:slot_type, :position])
    |> foreign_key_constraint(:week_id)
  end
end
