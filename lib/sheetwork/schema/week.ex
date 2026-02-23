defmodule Sheetwork.Schema.Week do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Schema.Day

  schema "weeks" do
    field :start_date, :date
    field :end_date, :date
    field :quote_text, :string
    field :quote_author, :string
    field :config, :map, default: %{}
    field :pdf_bytes, :binary
    field :pdf_cached_at, :utc_datetime

    has_many :days, Day

    timestamps(type: :utc_datetime)
  end

  def changeset(week, attrs) do
    week
    |> cast(attrs, [:start_date, :end_date, :quote_text, :quote_author, :config])
    |> validate_required([:start_date, :end_date])
  end

  def changeset(week, attrs, _metadata), do: changeset(week, attrs)
end
