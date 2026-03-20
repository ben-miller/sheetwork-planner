defmodule Sheetwork.Schema.RoutineTemplateSnapshot do
  use Ecto.Schema
  import Ecto.Changeset

  schema "routine_template_snapshots" do
    field :valid_from, :date
    field :snapshot, {:array, :map}

    timestamps(type: :utc_datetime)
  end

  def changeset(snapshot, attrs) do
    snapshot
    |> cast(attrs, [:valid_from, :snapshot])
    |> validate_required([:valid_from, :snapshot])
    |> unique_constraint(:valid_from)
  end
end
