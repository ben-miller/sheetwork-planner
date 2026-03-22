defmodule Sheetwork.Schema.Container do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.{Task, SlotTrack}

  schema "containers" do
    field :kind,     :string
    field :position, :integer

    belongs_to :slot_track, SlotTrack
    belongs_to :day,  Sheetwork.Schema.Day
    belongs_to :week, Sheetwork.Schema.Week

    has_many :tasks, Task

    timestamps(type: :utc_datetime)
  end

  def changeset(container, attrs) do
    container
    |> cast(attrs, [:kind, :slot_track_id, :day_id, :week_id, :position])
    |> validate_required([:kind])
  end
end
