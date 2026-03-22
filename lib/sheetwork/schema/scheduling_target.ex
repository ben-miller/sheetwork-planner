defmodule Sheetwork.Schema.SchedulingTarget do
  use Ecto.Schema
  import Ecto.Changeset

  schema "scheduling_targets" do
    field :name,         :string
    field :display_name, :string
    field :target,       :string

    timestamps(type: :utc_datetime)
  end

  def changeset(st, attrs) do
    st
    |> cast(attrs, [:name, :display_name, :target])
    |> validate_required([:name])
    |> unique_constraint(:name)
  end
end
