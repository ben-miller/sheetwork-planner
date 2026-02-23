defmodule Sheetwork.Schema.Hint do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.{Section, Tag}

  schema "hints" do
    field :position, :integer
    field :text, :string

    belongs_to :section, Section
    many_to_many :only_tags, Tag, join_through: "hint_only_tags"
    many_to_many :except_tags, Tag, join_through: "hint_except_tags"

    timestamps(type: :utc_datetime)
  end

  def changeset(hint, attrs) do
    hint
    |> cast(attrs, [:position, :text, :section_id])
    |> validate_required([:position, :section_id])
    |> foreign_key_constraint(:section_id)
  end
end
