defmodule TriviaBuzzer.TeamsTest do
  use TriviaBuzzer.DataCase

  import TriviaBuzzer.Fixtures
  alias TriviaBuzzer.Teams

  describe "join_team/3" do
    setup do
      game = game_fixture()
      player = player_fixture(game)
      red = team_fixture(game, "Red")
      {:ok, _} = Teams.join_team(game.id, player.id, red.id)
      %{game: game, player: player, red: red}
    end

    test "moves the player to the new team", %{game: game, player: player} do
      blue = team_fixture(game, "Blue")
      assert {:ok, _} = Teams.join_team(game.id, player.id, blue.id)

      assert [%{name: "Red", players: []}, %{name: "Blue", players: [%{name: "Ada"}]}] =
               Teams.list_teams_for_game(game.id)
    end

    test "refuses a team of another game and keeps the current team", ctx do
      other_team = team_fixture(game_fixture())

      assert {:error, :team_not_found} =
               Teams.join_team(ctx.game.id, ctx.player.id, other_team.id)

      assert Teams.get_player_team_membership(ctx.player.id).team_id == ctx.red.id
    end

    test "keeps the current team when the new team was just deleted", ctx do
      blue = team_fixture(ctx.game, "Blue")
      {:ok, _} = Teams.delete_team(blue)

      assert {:error, :team_not_found} = Teams.join_team(ctx.game.id, ctx.player.id, blue.id)
      assert Teams.get_player_team_membership(ctx.player.id).team_id == ctx.red.id
    end

    test "refuses a player of another game", ctx do
      outsider = player_fixture(game_fixture())

      assert {:error, :player_not_found} = Teams.join_team(ctx.game.id, outsider.id, ctx.red.id)
    end
  end

  test "deleting a team twice returns an error" do
    team = team_fixture(game_fixture())
    assert {:ok, _} = Teams.delete_team(team)
    assert {:error, _} = Teams.delete_team(team)
  end

  test "names are trimmed before the uniqueness check" do
    game = game_fixture()
    assert team_fixture(game, " Red ").name == "Red"
    assert {:error, changeset} = Teams.create_team(%{name: "Red  ", game_id: game.id})
    assert %{name: ["has already been taken"]} = errors_on(changeset)
  end

  describe "points" do
    test "are changed in the database, so stale copies do not lose updates" do
      team = team_fixture(game_fixture())

      # Two host tabs both still hold the team with 0 points.
      assert {:ok, %{points: 5}} = Teams.add_points(team, 5)
      assert {:ok, %{points: 6}} = Teams.add_points(team, 1)
      assert {:ok, %{points: 1}} = Teams.subtract_points(team, 5)
      assert Teams.get_team!(team.id).points == 1
    end

    test "never go below zero" do
      team = team_fixture(game_fixture())
      {:ok, _} = Teams.add_points(team, 1)

      assert {:ok, %{points: 0}} = Teams.subtract_points(team, 5)
      assert Teams.get_team!(team.id).points == 0
    end

    test "return an error for a team that is gone" do
      team = team_fixture(game_fixture())
      {:ok, _} = Teams.delete_team(team)

      assert {:error, :not_found} = Teams.add_points(team, 1)
    end
  end
end
