defmodule TriviaBuzzer.RateLimiter do
  @moduledoc """
  A small in-memory, fixed-window rate limiter.

  Each named limit has a maximum number of hits per window, counted per key
  (normally a client IP address). Limits come from the application config:

      config :trivia_buzzer, TriviaBuzzer.RateLimiter,
        enabled: true,
        limits: [
          create_game: {20, :timer.hours(1)},
          game_lookup_miss: {20, :timer.minutes(1)}
        ]

  Counters live in an ETS table owned by this process, so they are per node
  and reset on restart. That is enough for a single-machine deployment.
  """

  use GenServer

  @table __MODULE__
  @sweep_interval :timer.minutes(1)

  @default_limits [
    # Games one client may create.
    create_game: {20, :timer.hours(1)},
    # Wrong game codes one client may try. Correct codes are never counted, so
    # a whole classroom behind one address can still join.
    game_lookup_miss: {20, :timer.minutes(1)}
  ]

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc """
  Records a hit. Returns `:ok` while the key is within the limit and
  `{:error, :rate_limited}` once it has gone over.
  """
  def hit(name, key) do
    case limit(name) do
      nil ->
        :ok

      {max, window} ->
        {bucket, expires_at} = bucket(window)
        id = {name, key, bucket}
        count = :ets.update_counter(@table, id, {2, 1}, {id, 0, expires_at})
        if count > max, do: {:error, :rate_limited}, else: :ok
    end
  rescue
    # The table is missing only if this process is down; never block on that.
    ArgumentError -> :ok
  end

  @doc """
  Checks whether the key is already over the limit, without recording a hit.
  """
  def check(name, key) do
    case limit(name) do
      nil ->
        :ok

      {max, window} ->
        {bucket, _expires_at} = bucket(window)

        case :ets.lookup(@table, {name, key, bucket}) do
          [{_id, count, _expires_at}] when count >= max -> {:error, :rate_limited}
          _ -> :ok
        end
    end
  rescue
    ArgumentError -> :ok
  end

  @doc "Forgets every counter. Meant for tests."
  def reset do
    :ets.delete_all_objects(@table)
    :ok
  end

  defp limit(name) do
    config = Application.get_env(:trivia_buzzer, __MODULE__, [])

    if Keyword.get(config, :enabled, true) do
      @default_limits |> Keyword.merge(Keyword.get(config, :limits, [])) |> Keyword.get(name)
    end
  end

  defp bucket(window) do
    now = System.monotonic_time(:millisecond)
    bucket = div(now, window)
    {bucket, (bucket + 1) * window}
  end

  @impl true
  def init(_opts) do
    :ets.new(@table, [:named_table, :public, :set, write_concurrency: true])
    schedule_sweep()
    {:ok, nil}
  end

  @impl true
  def handle_info(:sweep, state) do
    now = System.monotonic_time(:millisecond)
    :ets.select_delete(@table, [{{:_, :_, :"$1"}, [{:<, :"$1", now}], [true]}])
    schedule_sweep()
    {:noreply, state}
  end

  defp schedule_sweep, do: Process.send_after(self(), :sweep, @sweep_interval)
end
