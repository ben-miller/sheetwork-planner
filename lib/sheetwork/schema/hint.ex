defmodule Sheetwork.Schema.Hint do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.Section

  schema "hints" do
    field :position, :integer
    field :text, :string
    field :only_tags,   {:array, :string}, default: []
    field :except_tags, {:array, :string}, default: []

    belongs_to :section, Section

    timestamps(type: :utc_datetime)
  end

  def changeset(hint, attrs) do
    hint
    |> cast(attrs, [:position, :text, :only_tags, :except_tags, :section_id])
    |> validate_required([:position, :section_id])
    |> foreign_key_constraint(:section_id)
  end
end
