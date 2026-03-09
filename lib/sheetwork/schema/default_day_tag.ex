defmodule Sheetwork.Schema.DefaultDayTag do
  use Ecto.Schema

  @primary_key false
  schema "default_day_tags" do
    field :day_of_week, :integer
    field :tag_name, :string
  end
end
