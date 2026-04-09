defmodule Sheetwork.Schema.Document do
  use Ecto.Schema
  import Ecto.Changeset

  schema "documents" do
    field :slug, :string
    field :title, :string
    field :category, :string
    field :yaml_content, :string, default: ""
    timestamps(type: :utc_datetime)
  end

  def changeset(doc, attrs) do
    doc
    |> cast(attrs, [:slug, :title, :category, :yaml_content])
    |> validate_required([:slug, :title])
    |> validate_format(:slug, ~r/^[a-z0-9][a-z0-9-]*[a-z0-9]$|^[a-z0-9]$/,
      message: "must be lowercase letters, digits, and hyphens"
    )
    |> unique_constraint(:slug)
  end
end
