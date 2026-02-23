defmodule Sheetwork.Schema.Quote do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.Week

  schema "quotes" do
    field :text, :string
    field :author, :string
    belongs_to :week, Week
    timestamps(type: :utc_datetime)
  end

  def changeset(quote, attrs, _metadata), do: changeset(quote, attrs)

  def changeset(quote, attrs) do
    quote
    |> cast(attrs, [:text, :author, :week_id])
    |> validate_required([:week_id])
  end
end
