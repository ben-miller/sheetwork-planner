defmodule Sheetwork.Schema.Day do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.{Week, DailySchedule, Insertion, Tag, Container}

  schema "days" do
    field :date, :date
    field :day_of_week, :integer
    field :day_offers, {:array, :string}, default: []

    belongs_to :week, Week
    belongs_to :day_tags_container, Container
    has_one :schedule, DailySchedule
    has_many :insertions, Insertion
    many_to_many :tags, Tag, join_through: "day_tags"

    timestamps(type: :utc_datetime)
  end

  def changeset(day, attrs, _metadata), do: changeset(day, attrs)

  def changeset(day, attrs) do
    day
    |> cast(attrs, [:date, :day_of_week, :week_id, :day_tags_container_id, :day_offers])
    |> validate_required([:date, :day_of_week, :week_id])
    |> validate_inclusion(:day_of_week, 1..7)
    |> foreign_key_constraint(:week_id)
  end
end
