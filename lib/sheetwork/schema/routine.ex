defmodule Sheetwork.Schema.Routine do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.{DailySchedule, Section, Tag}

  schema "routines" do
    field :position, :integer
    field :name, :string
    field :kind, Ecto.Enum, values: [:routine, :hint_block], default: :routine
    field :separator, :string

    belongs_to :daily_schedule, DailySchedule
    has_many :sections, Section
    many_to_many :only_tags, Tag, join_through: "routine_only_tags"
    many_to_many :except_tags, Tag, join_through: "routine_except_tags"

    timestamps(type: :utc_datetime)
  end

  def changeset(routine, attrs) do
    routine
    |> cast(attrs, [:position, :name, :kind, :separator, :daily_schedule_id])
    |> validate_required([:position, :name, :daily_schedule_id])
    |> foreign_key_constraint(:daily_schedule_id)
  end
end
