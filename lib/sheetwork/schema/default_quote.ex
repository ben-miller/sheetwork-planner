defmodule Sheetwork.Schema.DefaultQuote do
  use Ecto.Schema

  @primary_key false
  schema "default_quote" do
    field :text,   :string
    field :author, :string
  end
end
