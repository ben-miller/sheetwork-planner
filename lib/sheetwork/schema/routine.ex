defmodule Sheetwork.Schema.Routine do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.{DailySchedule, Section}

  schema "routines" do
    field :position, :integer
    field :name, :string
    field :kind, Ecto.Enum, values: [:routine, :hint_block], default: :routine
    field :separator, :string
    field :only_tags,   {:array, :string}, default: []
    field :except_tags, {:array, :string}, default: []

    belongs_to :daily_schedule, DailySchedule
    has_many :sections, Section

    timestamps(type: :utc_datetime)
  end

  def changeset(routine, attrs) do
    routine
    |> cast(attrs, [:position, :name, :kind, :separator, :daily_schedule_id])
    |> validate_required([:position, :name, :daily_schedule_id])
    |> foreign_key_constraint(:daily_schedule_id)
  end
end
