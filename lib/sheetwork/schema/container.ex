defmodule Sheetwork.Schema.Container do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.Task

  schema "containers" do
    field :kind, :string
    field :name, :string

    has_many :tasks, Task

    timestamps(type: :utc_datetime)
  end

  def changeset(container, attrs) do
    container
    |> cast(attrs, [:kind, :name])
    |> validate_required([:kind])
  end
end
