defmodule Sheetwork.Schema.Section do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.{Routine, ChecklistItem, Hint}

  schema "sections" do
    field :position, :integer
    field :type, Ecto.Enum, values: [:checklist, :hint]
    field :name, :string

    belongs_to :routine, Routine
    has_many :checklist_items, ChecklistItem
    has_many :hints, Hint

    timestamps(type: :utc_datetime)
  end

  def changeset(section, attrs) do
    section
    |> cast(attrs, [:position, :type, :name, :routine_id])
    |> validate_required([:position, :type, :routine_id])
    |> foreign_key_constraint(:routine_id)
  end
end
