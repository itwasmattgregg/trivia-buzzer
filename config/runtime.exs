import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/triviaBuzzer start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :trivia_buzzer, TriviaBuzzerWeb.Endpoint, server: true
end

if config_env() == :prod do
  # Configure SQLite database path
  # Uses /data directory which will be mounted as a Fly.io volume
  # The volume mount creates the directory automatically - we don't need to create it
  database_path = "/data/trivia_buzzer.db"

  # SQLite works best with pool_size: 1 due to file locking and connection isolation
  # Multiple connections can cause visibility issues where tables created by migrations
  # aren't immediately visible to other connections in the pool
  # Migrations will disable WAL mode to avoid checkpoint/synchronization issues
  config :trivia_buzzer, TriviaBuzzer.Repo,
    database: database_path,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "1"),
    # The rollback journal instead of WAL: one file on the volume, and every
    # connection sees a migration's tables immediately.
    journal_mode: :delete,
    queue_target: 5_000,
    queue_interval: 1_000,
    timeout: 30_000

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  # How many proxies sit in front of the app; used to find the real client
  # address for rate limiting. 1 = Fly.io only, 2 = Cloudflare in front of Fly.io.
  config :trivia_buzzer,
    trusted_proxy_hops: String.to_integer(System.get_env("TRUSTED_PROXY_HOPS") || "1")

  host = System.get_env("PHX_HOST") || "example.com"
  port = String.to_integer(System.get_env("PORT") || "4000")

  config :trivia_buzzer, TriviaBuzzerWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://hexdocs.pm/plug_cowboy/Plug.Cowboy.html
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0},
      port: port
    ],
    secret_key_base: secret_key_base,
    check_origin: [
      "https://#{host}",
      "https://trivia-buzzer.com",
      "https://www.trivia-buzzer.com"
    ]
end
