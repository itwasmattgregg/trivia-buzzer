defmodule TriviaBuzzer.Scheduler.CleanupSchedulerTest do
  use TriviaBuzzer.DataCase

  import ExUnit.CaptureLog

  alias TriviaBuzzer.Games.Game
  alias TriviaBuzzer.Scheduler.CleanupScheduler

  defp insert_old_game do
    created_at =
      NaiveDateTime.utc_now()
      |> NaiveDateTime.add(-25 * 60 * 60)
      |> NaiveDateTime.truncate(:second)

    Repo.insert!(%Game{
      name: "Old",
      game_code: "OLD",
      admin_token: "token",
      inserted_at: created_at,
      updated_at: created_at
    })
  end

  defp eventually(fun, attempts \\ 100) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(10) && eventually(fun, attempts - 1)
    end
  end

  test "runs the first cleanup after the initial delay and then repeats" do
    insert_old_game()

    start_supervised!(
      {CleanupScheduler, name: :cleanup_repeat, enabled: true, initial_delay: 1, interval: 10}
    )

    assert eventually(fn -> Repo.aggregate(Game, :count) == 0 end)

    insert_old_game()
    assert eventually(fn -> Repo.aggregate(Game, :count) == 0 end)
  end

  test "by default the first run is after a minute and later runs every hour" do
    assert {:ok, config} = CleanupScheduler.init(enabled: true)
    assert config.initial_delay == 60_000
    assert config.interval == 3_600_000
  end

  test "a failing cleanup is logged and the next run is still scheduled" do
    # DDL is transactional in SQLite, so the sandbox restores the table after the test.
    Repo.query!("ALTER TABLE games RENAME TO games_missing")

    log =
      capture_log(fn ->
        assert {:noreply, _} =
                 CleanupScheduler.handle_info(:cleanup, %{enabled: true, interval: 1})
      end)

    assert log =~ "Cleanup of old games failed"
    assert_receive :cleanup
  end

  test "is disabled in the test environment: the supervised process runs without a timer" do
    assert %{enabled: false} = :sys.get_state(CleanupScheduler)

    assert {:ok, config} = CleanupScheduler.init(initial_delay: 0)
    refute config.enabled
    refute_receive :cleanup, 50
  end
end
