defmodule Sheetwork.Schema.SlotTrack do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.Container

  schema "slot_tracks" do
    field :name,         :string
    field :display_name, :string
    field :scope,        :string, default: "day"
    field :tags,         {:array, :string}, default: []
    field :offers,       {:array, :string}, default: []
    field :target,       :string
    field :important,    :boolean, default: false

    has_many :containers, Container

    timestamps(type: :utc_datetime)
  end

  def changeset(slot_track, attrs, _metadata), do: changeset(slot_track, attrs)

  def changeset(slot_track, attrs) do
    slot_track
    |> cast(attrs, [:name, :display_name, :scope, :tags, :offers, :target, :important])
    |> validate_required([:name, :scope])
    |> validate_inclusion(:scope, ["day", "week"])
    |> unique_constraint(:name)
  end
end
