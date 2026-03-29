defmodule Sheetwork.Repo do
  @moduledoc false

  use Ecto.Repo,
    otp_app: :sheetwork,
    adapter: Ecto.Adapters.Postgres
end
