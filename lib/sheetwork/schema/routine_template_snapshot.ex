defmodule Sheetwork.Schema.RoutineTemplateSnapshot do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.RoutineTemplate

  schema "routine_template_snapshots" do
    field :valid_from, :date
    field :snapshot, {:array, :map}
    belongs_to :routine_template, RoutineTemplate

    timestamps(type: :utc_datetime)
  end

  def changeset(snapshot, attrs) do
    snapshot
    |> cast(attrs, [:routine_template_id, :valid_from, :snapshot])
    |> validate_required([:routine_template_id, :valid_from, :snapshot])
    |> unique_constraint([:routine_template_id, :valid_from])
  end
end
