defmodule Sheetwork.Schema.WeekSlot do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.{Week, Container}

  schema "week_slots" do
    field :slot_type, :string
    field :position, :integer

    belongs_to :week, Week
    belongs_to :container, Container

    # Virtual — populated by Importer (in-memory) or by preloading container.tasks (DB).
    field :tasks, {:array, :any}, virtual: true, default: []

    timestamps(type: :utc_datetime)
  end

  def changeset(slot, attrs) do
    slot
    |> cast(attrs, [:slot_type, :position, :week_id, :container_id])
    |> validate_required([:slot_type, :position])
    |> foreign_key_constraint(:week_id)
    |> foreign_key_constraint(:container_id)
  end
end
