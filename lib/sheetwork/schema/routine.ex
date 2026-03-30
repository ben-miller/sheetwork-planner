defmodule Sheetwork.Schema.Routine do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.{DailySchedule, Container}

  schema "routines" do
    field :position, :integer
    field :name, :string
    field :kind, Ecto.Enum, values: [:routine, :hint_block, :delimiter, :core_habits], default: :routine
    field :only_tags,   {:array, :string}, default: []
    field :except_tags, {:array, :string}, default: []

    belongs_to :daily_schedule, DailySchedule
    belongs_to :container, Container

    # Virtual — populated by Importer (in-memory) or by preloading container.tasks (DB).
    field :tasks, {:array, :any}, virtual: true, default: []
    field :highlight,   :boolean, virtual: true, default: false
    field :important,   :boolean, virtual: true, default: false
    field :new_column,  :boolean, virtual: true, default: false

    timestamps(type: :utc_datetime)
  end

  def changeset(routine, attrs) do
    routine
    |> cast(attrs, [:position, :name, :kind, :daily_schedule_id, :container_id])
    |> validate_required([:position, :name, :daily_schedule_id])
    |> foreign_key_constraint(:daily_schedule_id)
    |> foreign_key_constraint(:container_id)
  end
end
