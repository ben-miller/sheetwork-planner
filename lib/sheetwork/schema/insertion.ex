defmodule Sheetwork.Schema.Insertion do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.{Day, ChecklistItem}

  schema "insertions" do
    field :name, :string
    field :display_name, :string

    belongs_to :day, Day
    has_many :insertion_items, ChecklistItem, foreign_key: :insertion_id

    timestamps(type: :utc_datetime)
  end

  def changeset(insertion, attrs, _metadata), do: changeset(insertion, attrs)

  def changeset(insertion, attrs) do
    insertion
    |> cast(attrs, [:name, :display_name, :day_id])
    |> validate_required([:name, :day_id])
    |> foreign_key_constraint(:day_id)
  end
end
