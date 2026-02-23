defmodule Sheetwork.Schema.Tag do
  use Ecto.Schema
  import Ecto.Changeset

  schema "tags" do
    field :name, :string
    field :label, :string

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
