defmodule Sheetwork.Schema.NamedList do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.{Day, NamedListItem}

  schema "named_lists" do
    field :name, :string
    field :display_name, :string

    belongs_to :day, Day
    has_many :named_list_items, NamedListItem

    timestamps(type: :utc_datetime)
  end

  def changeset(list, attrs) do
    list
    |> cast(attrs, [:name, :display_name, :day_id])
    |> validate_required([:name, :day_id])
    |> foreign_key_constraint(:day_id)
  end
end
