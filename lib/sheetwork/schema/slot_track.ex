defmodule Sheetwork.Schema.SlotTrack do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Accounts.User
  alias Sheetwork.Schema.Container

  schema "slot_tracks" do
    field :name,         :string
    field :display_name, :string
    field :scope,        :string, default: "day"
    field :offers,       {:array, :string}, default: []

    belongs_to :user, User
    has_many :containers, Container

    timestamps(type: :utc_datetime)
  end

  def changeset(slot_track, attrs, _metadata), do: changeset(slot_track, attrs)

  def changeset(slot_track, attrs) do
    slot_track
    |> cast(attrs, [:name, :display_name, :scope, :offers, :user_id])
    |> validate_required([:name, :display_name, :scope, :user_id])
    |> validate_inclusion(:scope, ["day", "week"])
    |> unique_constraint([:user_id, :name])
  end
end
