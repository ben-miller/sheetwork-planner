defmodule Sheetwork.Schema.Tag do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.Day

  schema "tags" do
    field :name, :string
    field :label, :string

    many_to_many :days, Day, join_through: "day_tags"

    timestamps(type: :utc_datetime)
  end

  def changeset(tag, attrs) do
    tag
    |> cast(attrs, [:name, :label])
    |> validate_required([:name, :label])
    |> unique_constraint(:name)
  end

  def changeset(tag, attrs, _metadata), do: changeset(tag, attrs)
end
