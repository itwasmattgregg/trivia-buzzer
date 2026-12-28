defmodule TriviaBuzzer.Games.CleanupTest do
  use TriviaBuzzer.DataCase

  alias TriviaBuzzer.Games.Cleanup
  alias TriviaBuzzer.Games.Game
  alias TriviaBuzzer.Players.Player
  alias TriviaBuzzer.Teams.{Team, TeamMembership}

  @hour 60 * 60

  # Inserts a game created `age` seconds ago with two players and one team;
  # the first player is on the team.
  defp insert_game(code, age) do
    created_at =
      NaiveDateTime.utc_now() |> NaiveDateTime.add(-age) |> NaiveDateTime.truncate(:second)

    timestamps = [inserted_at: created_at, updated_at: created_at]

    game =
      Repo.insert!(
        struct!(Game, [name: code, game_code: code, admin_token: "token-" <> code] ++ timestamps)
      )

    player = Repo.insert!(struct!(Player, [name: "Ann", game_id: game.id] ++ timestamps))
    Repo.insert!(struct!(Player, [name: "Bob", game_id: game.id] ++ timestamps))
    team = Repo.insert!(struct!(Team, [name: "Reds", game_id: game.id] ++ timestamps))

    Repo.insert!(struct!(TeamMembership, [player_id: player.id, team_id: team.id] ++ timestamps))

    game
  end

  defp counts, do: Enum.map([Game, Player, Team, TeamMembership], &Repo.aggregate(&1, :count))

  test "deletes old games with their players, teams and memberships, and keeps fresh ones" do
    insert_game("OLD", 25 * @hour)
    fresh = insert_game("FRESH", @hour)
    assert counts() == [2, 4, 2, 2]

    assert Cleanup.cleanup_old_games() == 1

    assert counts() == [1, 2, 1, 1]
    assert [%Game{game_code: "FRESH"}] = Repo.all(Game)
    assert Enum.all?(Repo.all(Player), &(&1.game_id == fresh.id))

    assert [%TeamMembership{team: team, player: player}] =
             TeamMembership |> Repo.all() |> Repo.preload([:team, :player])

    assert team.game_id == fresh.id
    assert player.game_id == fresh.id
  end

  test "the cutoff is 24 hours after creation" do
    insert_game("JUST-UNDER", 24 * @hour - 60)
    insert_game("JUST-OVER", 24 * @hour + 60)

    assert Cleanup.cleanup_old_games() == 1
    assert [%Game{game_code: "JUST-UNDER"}] = Repo.all(Game)
  end

  test "does nothing when there are no old games" do
    insert_game("FRESH", @hour)

    assert Cleanup.cleanup_old_games() == 0
    assert counts() == [1, 2, 1, 1]
  end

  test "game_stats/0 counts old and recent games" do
    assert Cleanup.game_stats() == %{total_games: 0, old_games: 0, recent_games: 0}

    insert_game("OLD", 25 * @hour)
    insert_game("FRESH1", @hour)
    insert_game("FRESH2", 2 * @hour)

    assert Cleanup.game_stats() == %{total_games: 3, old_games: 1, recent_games: 2}
  end

  test "SQLite foreign keys are enforced, which the cascading delete relies on" do
    assert %{rows: [[1]]} = Repo.query!("PRAGMA foreign_keys")
  end
end
