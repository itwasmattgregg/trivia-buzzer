defmodule TriviaBuzzer.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      # Start the Ecto repository
      TriviaBuzzer.Repo,
      # Run pending migrations before anything uses the database. The SQLite
      # file lives on a volume that only the running machine can see, so this
      # cannot be left to a separate release command.
      {Ecto.Migrator,
       repos: Application.fetch_env!(:trivia_buzzer, :ecto_repos), skip: skip_migrations?()},
      # Counters for the rate limits on creating and looking up games
      TriviaBuzzer.RateLimiter,
      # Start the cleanup scheduler
      TriviaBuzzer.Scheduler.CleanupScheduler,
      # Start the Telemetry supervisor
      TriviaBuzzerWeb.Telemetry,
      # Start the PubSub system
      {Phoenix.PubSub, name: TriviaBuzzer.PubSub},
      # Start the Endpoint (http/https)
      TriviaBuzzerWeb.Endpoint
    ]

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: TriviaBuzzer.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    TriviaBuzzerWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  # Migrations run on boot only inside a release. In development and test they
  # are run with `mix ecto.migrate` / `mix test` as usual.
  defp skip_migrations? do
    System.get_env("RELEASE_NAME") == nil
  end
end
