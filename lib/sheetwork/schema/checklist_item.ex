defmodule Sheetwork.Schema.ChecklistItem do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.Section

  schema "checklist_items" do
    field :position, :integer
    field :type, Ecto.Enum, values: [:item, :sub_checklist]
    field :text, :string
    field :important, :boolean, default: false

    belongs_to :section, Section
    belongs_to :parent, __MODULE__
    has_many :children, __MODULE__, foreign_key: :parent_id

    timestamps(type: :utc_datetime)
  end

  def changeset(item, attrs) do
    item
    |> cast(attrs, [:position, :type, :text, :important, :section_id, :parent_id])
    |> validate_required([:position, :type, :section_id])
    |> foreign_key_constraint(:section_id)
    |> foreign_key_constraint(:parent_id)
  end
end
