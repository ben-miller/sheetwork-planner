defmodule Sheetwork.Schema.DefaultMeta do
  use Ecto.Schema

  @primary_key false
  schema "default_meta" do
    field :data, :map, default: %{}
  end
end
