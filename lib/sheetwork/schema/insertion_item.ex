defmodule Sheetwork.Schema.InsertionItem do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.Insertion

  schema "insertion_items" do
    field :position, :integer
    field :text, :string
    field :important, :boolean, default: false
    field :appointment, :boolean, default: false
    field :core_task,   :boolean, default: false
    field :highlight,   :boolean, default: false
    field :start_time,  :string
    field :end_time,    :string

    belongs_to :insertion, Insertion

    timestamps(type: :utc_datetime)
  end

  def changeset(item, attrs, _metadata), do: changeset(item, attrs)

  def changeset(item, attrs) do
    item
    |> cast(attrs, [:position, :text, :important, :appointment, :core_task, :highlight, :start_time, :end_time, :insertion_id])
    |> validate_required([:position, :insertion_id])
    |> foreign_key_constraint(:insertion_id)
  end
end
