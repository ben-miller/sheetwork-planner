defmodule Sheetwork.Schema.Task do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.Container

  schema "tasks" do
    field :kind,      Ecto.Enum, values: [:item, :hint, :separator, :slot, :routine, :hint_block]
    field :text,      :string
    field :order_key, :string

    field :important,   :boolean, default: false
    field :appointment, :boolean, default: false
    field :core_task,   :boolean, default: false
    field :highlight,   :boolean, default: false

    field :only_insert, {:array, :string}, default: []
    field :only_tags,   {:array, :string}, default: []
    field :except_tags, {:array, :string}, default: []

    field :satisfies, {:array, :string}, default: []
    field :applies,   {:array, :string}, default: []
    field :requires,  :string
    field :prefers,   {:array, :string}, default: []
    field :short_name, :string
    field :slot_name,  :string
    field :separator,  :string

    belongs_to :container, Container
    belongs_to :parent,    __MODULE__
    has_many   :children,  __MODULE__, foreign_key: :parent_id

    timestamps(type: :utc_datetime)
  end

  def changeset(task, attrs) do
    task
    |> cast(attrs, [
      :kind, :text, :order_key, :important, :appointment, :core_task, :highlight,
      :only_insert, :only_tags, :except_tags, :satisfies, :applies, :requires, :prefers, :short_name, :slot_name,
      :separator, :container_id, :parent_id
    ])
    |> validate_required([:kind, :order_key, :container_id])
    |> foreign_key_constraint(:container_id)
    |> foreign_key_constraint(:parent_id)
  end
end
