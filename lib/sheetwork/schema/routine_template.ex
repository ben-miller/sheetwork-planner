defmodule Sheetwork.Schema.RoutineTemplate do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.Container

  schema "routine_template" do
    belongs_to :container, Container

    timestamps(type: :utc_datetime)
  end

  def changeset(rt, attrs) do
    rt
    |> cast(attrs, [:container_id])
    |> validate_required([:container_id])
    |> foreign_key_constraint(:container_id)
  end
end
