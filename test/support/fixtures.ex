defmodule TriviaBuzzer.Fixtures do
  @moduledoc """
  Helpers for creating games, players and teams in tests.
  """

  alias TriviaBuzzer.{Games, Players, Teams}

  def game_fixture(name \\ "Quiz night") do
    {:ok, game} = Games.create_game_with_codes(name)
    game
  end

  def player_fixture(game, name \\ "Ada") do
    {:ok, player} = Players.create_player(%{name: name, game_id: game.id})
    player
  end

  def team_fixture(game, name \\ "Red") do
    {:ok, team} = Teams.create_team(%{name: name, game_id: game.id})
    team
  end
end
