defmodule Sheetwork.Schema.RoutineTemplate do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Accounts.User
  alias Sheetwork.Schema.Container

  schema "routine_template" do
    belongs_to :user, User
    belongs_to :container, Container

    timestamps(type: :utc_datetime)
  end

  def changeset(rt, attrs) do
    rt
    |> cast(attrs, [:container_id, :user_id])
    |> validate_required([:container_id, :user_id])
    |> foreign_key_constraint(:container_id)
    |> foreign_key_constraint(:user_id)
  end
end
