defmodule Sheetwork.Schema.ReflectionPrompt do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.Week

  schema "reflection_prompts" do
    field :position, :integer
    field :text, :string
    field :only_tags,   {:array, :string}, default: []
    field :except_tags, {:array, :string}, default: []

    belongs_to :week, Week

    timestamps(type: :utc_datetime)
  end

  def changeset(prompt, attrs) do
    prompt
    |> cast(attrs, [:position, :text, :week_id])
    |> validate_required([:position, :text, :week_id])
    |> foreign_key_constraint(:week_id)
  end
end
