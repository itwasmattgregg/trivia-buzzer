defmodule TriviaBuzzer.Scheduler.CleanupScheduler do
  @moduledoc """
  GenServer that deletes old games about a minute after boot and then every hour.

  The defaults can be overridden in the application config (or with `start_link/1` options):

      config :trivia_buzzer, TriviaBuzzer.Scheduler.CleanupScheduler,
        enabled: true,
        initial_delay: :timer.minutes(1),
        interval: :timer.hours(1)

  With `enabled: false` the process starts but never schedules a cleanup.
  """

  use GenServer
  require Logger

  alias TriviaBuzzer.Games.Cleanup

  # The first run waits until the boot-time migration check in TriviaBuzzer.Application is done.
  @defaults [enabled: true, initial_delay: :timer.minutes(1), interval: :timer.hours(1)]

  # Client API

  def start_link(opts) do
    {name, opts} = Keyword.pop(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  # Server callbacks

  @impl true
  def init(opts) do
    config =
      @defaults
      |> Keyword.merge(Application.get_env(:trivia_buzzer, __MODULE__, []))
      |> Keyword.merge(opts)
      |> Map.new()

    schedule_cleanup(config, config.initial_delay)
    {:ok, config}
  end

  @impl true
  def handle_info(:cleanup, config) do
    run_cleanup()
    schedule_cleanup(config, config.interval)
    {:noreply, config}
  end

  # A failed run (database busy, tables not migrated yet) must not take the scheduler
  # down; the next run will retry.
  defp run_cleanup do
    count = Cleanup.cleanup_old_games()
    %{total_games: remaining} = Cleanup.game_stats()
    Logger.info("Cleanup completed: removed #{count} old games, #{remaining} games remain")
  rescue
    error ->
      Logger.error("Cleanup of old games failed: " <> Exception.message(error))
  catch
    kind, reason ->
      Logger.error("Cleanup of old games failed: " <> Exception.format_banner(kind, reason))
  end

  defp schedule_cleanup(%{enabled: true}, delay), do: Process.send_after(self(), :cleanup, delay)
  defp schedule_cleanup(_config, _delay), do: :ok
end
