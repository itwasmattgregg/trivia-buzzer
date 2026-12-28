defmodule TriviaBuzzer.PlayersTest do
  use TriviaBuzzer.DataCase

  import TriviaBuzzer.Fixtures
  alias TriviaBuzzer.Players

  test "delete_player_in_game/2 only deletes players of that game" do
    game = game_fixture()
    player = player_fixture(game)

    assert {:error, :not_found} = Players.delete_player_in_game(game_fixture().id, player.id)
    assert Players.get_player(player.id)

    assert {:ok, _} = Players.delete_player_in_game(game.id, player.id)
    refute Players.get_player(player.id)
  end

  test "names are trimmed and limited to 50 characters" do
    game = game_fixture()
    assert player_fixture(game, "  Ada ").name == "Ada"

    attrs = %{name: String.duplicate("a", 51), game_id: game.id}
    assert {:error, changeset} = Players.create_player(attrs)
    assert %{name: ["should be at most 50 character(s)"]} = errors_on(changeset)

    assert {:error, changeset} = Players.create_player(%{attrs | name: "  "})
    assert %{name: ["can't be blank"]} = errors_on(changeset)
  end

  test "list_players_for_game/1 lists players in the order they joined" do
    game = game_fixture()
    for name <- ~w(Zoe Ada Max), do: player_fixture(game, name)

    assert ~w(Zoe Ada Max) = Enum.map(Players.list_players_for_game(game.id), & &1.name)
  end
end
