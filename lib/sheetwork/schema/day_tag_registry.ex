defmodule Sheetwork.Schema.DayTagRegistry do
  use Ecto.Schema
  import Ecto.Changeset

  schema "day_tag_registry" do
    field :name, :string
    many_to_many :days, Sheetwork.Schema.Day,
      join_through: "day_day_tags",
      join_keys: [day_tag_registry_id: :id, day_id: :id]
    timestamps(type: :utc_datetime)
  end

  def changeset(tag, attrs, _meta), do: changeset(tag, attrs)

  def changeset(tag, attrs) do
    tag
    |> cast(attrs, [:name])
    |> validate_required([:name])
    |> unique_constraint(:name)
  end
end
