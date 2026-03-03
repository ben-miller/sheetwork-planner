defmodule Sheetwork.Schema.ChecklistItem do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.{Section, Insertion, Tag}

  schema "checklist_items" do
    field :position, :integer
    field :type, Ecto.Enum, values: [:item, :sub_checklist, :insert, :separator]
    field :text, :string
    field :important, :boolean, default: false
    field :appointment, :boolean, default: false
    field :core_task,   :boolean, default: false
    field :highlight,   :boolean, default: false
    field :slot_name, :string
    field :tags, {:array, :map}, default: []
    field :short_name, :string
    field :only_insert, {:array, :string}, default: []

    belongs_to :section, Section
    belongs_to :parent, __MODULE__
    belongs_to :insertion, Insertion
    has_many :children, __MODULE__, foreign_key: :parent_id
    many_to_many :only_tags, Tag, join_through: "checklist_item_only_tags"
    many_to_many :except_tags, Tag, join_through: "checklist_item_except_tags"

    timestamps(type: :utc_datetime)
  end

  def changeset(item, attrs, _metadata), do: changeset(item, attrs)

  def changeset(item, attrs) do
    item
    |> cast(attrs, [:position, :type, :text, :important, :appointment, :core_task, :highlight, :slot_name, :tags, :short_name, :only_insert, :section_id, :parent_id, :insertion_id])
    |> validate_required([:position, :type])
    |> foreign_key_constraint(:section_id)
    |> foreign_key_constraint(:parent_id)
    |> foreign_key_constraint(:insertion_id)
  end
end
