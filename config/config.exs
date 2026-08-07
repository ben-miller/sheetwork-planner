# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :sheetwork, :scopes,
  user: [
    default: true,
    module: Sheetwork.Accounts.Scope,
    assign_key: :current_scope,
    access_path: [:user, :id],
    schema_key: :user_id,
    schema_type: :id,
    schema_table: :users,
    test_data_fixture: Sheetwork.AccountsFixtures,
    test_setup_helper: :register_and_log_in_user
  ]

config :sheetwork,
  ecto_repos: [Sheetwork.Repo],
  generators: [timestamp_type: :utc_datetime],
  # Worksheet index UI layout. Options: :sidebar | :grid
  worksheet_index_layout: :grid

# Path to the installed sheetwork-typst Typst package. Configured under
# :sheetwork_pdf (the shared NIF package's own app name), not :sheetwork,
# since sheetwork_pdf reads its own app config regardless of which app
# depends on it. Override in dev.exs/test.exs to point at the local git repo.
config :sheetwork_pdf,
  sheetwork_typst_path:
    Path.expand("~/Library/Application Support/typst/packages/local/sheetwork/0.1.0")

# Configure the endpoint
config :sheetwork, SheetworkWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: SheetworkWeb.ErrorHTML, json: SheetworkWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Sheetwork.PubSub,
  live_view: [signing_salt: "OgwKJ5Tv"]

# Configure the mailer
#
# By default it uses the "Local" adapter which stores the emails
# locally. You can see the emails in your browser, at "/dev/mailbox".
#
# For production it's recommended to configure a different adapter
# at the `config/runtime.exs`.
config :sheetwork, Sheetwork.Mailer, adapter: Swoosh.Adapters.Local

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  sheetwork: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.1.12",
  sheetwork: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__)
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

config :backpex, :pubsub_server, Sheetwork.PubSub

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
