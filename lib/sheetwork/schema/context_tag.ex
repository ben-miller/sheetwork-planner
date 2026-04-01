defmodule Sheetwork.Schema.ContextTag do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.Day

  schema "context_tags" do
    field :name, :string

    many_to_many :days, Day,
      join_through: "day_context_tags",
      join_keys: [context_tag_id: :id, day_id: :id]

    timestamps(type: :utc_datetime)
  end

  def changeset(tag, attrs) do
    tag
    |> cast(attrs, [:name])
    |> validate_required([:name])
    |> unique_constraint(:name)
  end

  def changeset(tag, attrs, _metadata), do: changeset(tag, attrs)
end
