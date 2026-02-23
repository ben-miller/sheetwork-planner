defmodule Sheetwork.Schema.ReflectionPrompt do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.{Week, Tag}

  schema "reflection_prompts" do
    field :position, :integer
    field :text, :string

    belongs_to :week, Week
    many_to_many :only_tags, Tag, join_through: "reflection_prompt_only_tags"
    many_to_many :except_tags, Tag, join_through: "reflection_prompt_except_tags"

    timestamps(type: :utc_datetime)
  end

  def changeset(prompt, attrs) do
    prompt
    |> cast(attrs, [:position, :text, :week_id])
    |> validate_required([:position, :text, :week_id])
    |> foreign_key_constraint(:week_id)
  end
end
