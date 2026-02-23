defmodule Sheetwork.Schema.Hint do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.Section

  schema "hints" do
    field :position, :integer
    field :text, :string

    belongs_to :section, Section

    timestamps(type: :utc_datetime)
  end

  def changeset(hint, attrs) do
    hint
    |> cast(attrs, [:position, :text, :section_id])
    |> validate_required([:position, :section_id])
    |> foreign_key_constraint(:section_id)
  end
end
