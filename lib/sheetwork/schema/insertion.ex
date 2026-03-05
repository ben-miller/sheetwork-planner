defmodule Sheetwork.Schema.Insertion do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.{Day, Container}

  schema "insertions" do
    field :name, :string
    field :display_name, :string

    belongs_to :day, Day
    belongs_to :container, Container

    # Virtual — populated by Importer (in-memory) or by preloading container.tasks (DB).
    field :tasks, {:array, :any}, virtual: true, default: []

    timestamps(type: :utc_datetime)
  end

  def changeset(insertion, attrs, _metadata), do: changeset(insertion, attrs)

  def changeset(insertion, attrs) do
    insertion
    |> cast(attrs, [:name, :display_name, :day_id, :container_id])
    |> validate_required([:name, :day_id])
    |> foreign_key_constraint(:day_id)
    |> foreign_key_constraint(:container_id)
  end
end
