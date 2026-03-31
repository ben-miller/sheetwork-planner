defmodule Sheetwork.Schema.Task do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.{Container, SlotTrack}

  schema "tasks" do
    field :kind,      Ecto.Enum, values: [:item, :hint, :separator, :spacer, :slot, :routine, :hint_block, :delimiter, :core_habits]
    field :text,      :string
    field :order_key, :string

    field :important,       :boolean, default: false
    field :appointment,     :boolean, default: false
    field :core_task,       :boolean, default: false
    field :highlight,       :boolean, default: false
    field :hide_when_empty, :boolean, default: false
    field :new_column,      :boolean, default: false

    field :only_insert, {:array, :string}, default: []
    field :only_tags,   {:array, :string}, default: []
    field :except_tags, {:array, :string}, default: []

    field :satisfies, {:array, :string}, default: []
    field :applies,   {:array, :string}, default: []
    field :requires,  :string
    field :prefers,   {:array, :string}, default: []
    field :short_name, :string

    # Virtual: populated from YAML during in-memory build; resolved to slot_track_id on persist.
    field :slot_name, :string, virtual: true

    belongs_to :slot_track, SlotTrack
    belongs_to :container, Container
    belongs_to :parent,    __MODULE__
    has_many   :children,  __MODULE__, foreign_key: :parent_id

    timestamps(type: :utc_datetime)
  end

  @doc "Convert a 1-based position integer to a zero-padded 6-digit lexicographic order key."
  def order_key(pos) when is_integer(pos) and pos >= 1 do
    String.pad_leading(Integer.to_string(pos), 6, "0")
  end

  def changeset(task, attrs) do
    task
    |> cast(attrs, [
      :kind, :text, :order_key, :important, :appointment, :core_task, :highlight, :new_column,
      :only_insert, :only_tags, :except_tags, :satisfies, :applies, :requires, :prefers,
      :short_name, :slot_track_id, :container_id, :parent_id
    ])
    |> validate_required([:kind, :order_key, :container_id])
    |> foreign_key_constraint(:container_id)
    |> foreign_key_constraint(:parent_id)
    |> foreign_key_constraint(:slot_track_id)
  end
end
