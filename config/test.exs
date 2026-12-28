import Config

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :trivia_buzzer, TriviaBuzzer.Repo,
  database: "priv/test#{System.get_env("MIX_TEST_PARTITION")}.db",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: 10

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :trivia_buzzer, TriviaBuzzerWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "KgMJx6XW3dbjlOlr2k0PQ7ztCeq5itpRH9EVdDRbiPhZHQQz568M6E/Rn4uIylAW",
  server: false

# Don't run the periodic cleanup against the SQL sandbox.
config :trivia_buzzer, TriviaBuzzer.Scheduler.CleanupScheduler, enabled: false

# In test we don't send emails.
config :trivia_buzzer, TriviaBuzzer.Mailer, adapter: Swoosh.Adapters.Test

# Print only warnings and errors during test
config :logger, level: :warn

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime
