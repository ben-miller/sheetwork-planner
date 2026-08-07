import Config

# Only in tests, remove the complexity from the password hashing algorithm
config :bcrypt_elixir, :log_rounds, 1

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :sheetwork, SheetworkWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "test_secret_key_base_replace_me_min_64_chars_xxxxxxxxxxxxxxxxxxxxxxxxxxx",
  server: false

# In test we don't send emails
config :sheetwork, Sheetwork.Mailer, adapter: Swoosh.Adapters.Test

# Disable swoosh api client as it is only required for production adapters
config :swoosh, :api_client, false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

# Point sheetwork-typst at the git repo for tests.
config :sheetwork_pdf, sheetwork_typst_path: Path.expand("../../sheetwork-typst", __DIR__)

config :sheetwork, Sheetwork.Repo,
  username: System.get_env("USER"),
  password: "",
  hostname: "localhost",
  database: "sheetwork_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2
