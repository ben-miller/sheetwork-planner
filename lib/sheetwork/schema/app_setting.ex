defmodule Sheetwork.Schema.AppSetting do
  use Ecto.Schema
  import Ecto.Changeset

  alias Sheetwork.Accounts.User

  schema "app_settings" do
    field :key, :string
    field :value, :string
    belongs_to :user, User
    timestamps()
  end

  def changeset(setting, attrs) do
    setting
    |> cast(attrs, [:key, :value, :user_id])
    |> validate_required([:key, :user_id])
  end
end
