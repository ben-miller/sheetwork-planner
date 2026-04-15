defmodule Sheetwork.Schema.Week do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Accounts.User
  alias Sheetwork.Schema.{Day, Container}

  schema "weeks" do
    field :start_date, :date
    field :end_date, :date
    field :config, :map, default: %{}
    field :meta, :map, default: %{}
    field :pdf_bytes, :binary
    field :pdf_cached_at, :utc_datetime

    belongs_to :user, User
    has_many :days, Day
    has_many :week_slot_containers, Container, foreign_key: :week_id, where: [kind: "week_slot"]

    timestamps(type: :utc_datetime)
  end

  def changeset(week, attrs) do
    week
    |> cast(attrs, [:start_date, :end_date, :config, :user_id])
    |> validate_required([:start_date, :end_date, :user_id])
  end

  def changeset(week, attrs, _metadata), do: changeset(week, attrs)
end
