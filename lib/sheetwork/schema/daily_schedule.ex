defmodule Sheetwork.Schema.DailySchedule do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.{Day, Routine}

  schema "daily_schedules" do
    belongs_to :day, Day
    has_many :routines, Routine

    timestamps(type: :utc_datetime)
  end

  def changeset(schedule, attrs) do
    schedule
    |> cast(attrs, [:day_id])
    |> validate_required([:day_id])
    |> foreign_key_constraint(:day_id)
  end
end
