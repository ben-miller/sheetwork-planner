defmodule Sheetwork.Schema.Day do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.{Week, DailySchedule, NamedList, Tag}

  schema "days" do
    field :date, :date
    field :day_of_week, :integer

    belongs_to :week, Week
    has_one :schedule, DailySchedule
    has_many :named_lists, NamedList
    many_to_many :tags, Tag, join_through: "day_tags"

    timestamps(type: :utc_datetime)
  end

  def changeset(day, attrs, _metadata), do: changeset(day, attrs)

  def changeset(day, attrs) do
    day
    |> cast(attrs, [:date, :day_of_week, :week_id])
    |> validate_required([:date, :day_of_week, :week_id])
    |> validate_inclusion(:day_of_week, 1..7)
    |> foreign_key_constraint(:week_id)
  end
end
