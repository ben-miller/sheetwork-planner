defmodule Sheetwork.Schema.NamedListItem do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.NamedList

  schema "named_list_items" do
    field :position, :integer
    field :text, :string
    field :important, :boolean, default: false

    belongs_to :named_list, NamedList

    timestamps(type: :utc_datetime)
  end

  def changeset(item, attrs) do
    item
    |> cast(attrs, [:position, :text, :important, :named_list_id])
    |> validate_required([:position, :named_list_id])
    |> foreign_key_constraint(:named_list_id)
  end
end
