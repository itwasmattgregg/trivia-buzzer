defmodule TriviaBuzzer.RateLimiterTest do
  use ExUnit.Case, async: false

  alias TriviaBuzzer.RateLimiter

  setup do
    previous = Application.get_env(:trivia_buzzer, RateLimiter)
    Application.put_env(:trivia_buzzer, RateLimiter, limits: [test_limit: {3, 60_000}])
    RateLimiter.reset()

    on_exit(fn ->
      if previous,
        do: Application.put_env(:trivia_buzzer, RateLimiter, previous),
        else: Application.delete_env(:trivia_buzzer, RateLimiter)

      RateLimiter.reset()
    end)
  end

  test "allows hits up to the limit and refuses the rest" do
    assert [:ok, :ok, :ok, {:error, :rate_limited}, {:error, :rate_limited}] =
             for(_ <- 1..5, do: RateLimiter.hit(:test_limit, "1.2.3.4"))
  end

  test "counts each key separately" do
    for _ <- 1..4, do: RateLimiter.hit(:test_limit, "1.2.3.4")

    assert RateLimiter.hit(:test_limit, "5.6.7.8") == :ok
  end

  test "check/2 reports the state without counting" do
    for _ <- 1..10, do: assert(RateLimiter.check(:test_limit, "1.2.3.4") == :ok)

    for _ <- 1..3, do: RateLimiter.hit(:test_limit, "1.2.3.4")
    assert RateLimiter.check(:test_limit, "1.2.3.4") == {:error, :rate_limited}
  end

  test "unknown limits and a disabled limiter never refuse" do
    for _ <- 1..10, do: assert(RateLimiter.hit(:no_such_limit, "1.2.3.4") == :ok)

    Application.put_env(:trivia_buzzer, RateLimiter,
      enabled: false,
      limits: [test_limit: {1, 60_000}]
    )

    for _ <- 1..10, do: assert(RateLimiter.hit(:test_limit, "1.2.3.4") == :ok)
  end

  test "old windows are swept" do
    Application.put_env(:trivia_buzzer, RateLimiter, limits: [test_limit: {1, 1}])
    RateLimiter.hit(:test_limit, "1.2.3.4")
    Process.sleep(5)
    send(Process.whereis(RateLimiter), :sweep)
    :sys.get_state(RateLimiter)

    assert :ets.info(RateLimiter, :size) == 0
  end
end
