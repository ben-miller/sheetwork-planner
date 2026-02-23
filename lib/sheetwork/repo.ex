defmodule Sheetwork.Repo do
  use Ecto.Repo,
    otp_app: :sheetwork,
    adapter: Ecto.Adapters.Postgres
end
