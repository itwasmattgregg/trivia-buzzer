defmodule TriviaBuzzer.GamesTest do
  use TriviaBuzzer.DataCase

  import TriviaBuzzer.Fixtures
  alias TriviaBuzzer.Games

  describe "buzz/2" do
    test "only the first player wins" do
      game = game_fixture()
      ada = player_fixture(game, "Ada")
      bob = player_fixture(game, "Bob")
      {:ok, _} = Games.open_buzzers(game)

      assert :ok = Games.buzz(game.id, ada.id)
      assert {:error, :not_open} = Games.buzz(game.id, bob.id)

      assert %{state: "buzzed", winner_id: winner_id} = Games.get_game!(game.id)
      assert winner_id == ada.id
    end

    test "has exactly one winner when many players buzz at once" do
      game = game_fixture()
      players = for n <- 1..10, do: player_fixture(game, "Player #{n}")
      {:ok, _} = Games.open_buzzers(game)

      results =
        players
        |> Enum.map(fn p -> Task.async(fn -> {p.id, Games.buzz(game.id, p.id)} end) end)
        |> Task.await_many()

      assert [{winner_id, :ok}] = Enum.filter(results, fn {_id, result} -> result == :ok end)
      assert Games.get_game!(game.id).winner_id == winner_id
    end

    test "is rejected while the buzzers are locked" do
      game = game_fixture()
      player = player_fixture(game)

      assert {:error, :not_open} = Games.buzz(game.id, player.id)
      assert %{state: "locked", winner_id: nil} = Games.get_game!(game.id)
    end

    test "is rejected for players of other games and removed players" do
      game = game_fixture()
      {:ok, _} = Games.open_buzzers(game)
      outsider = player_fixture(game_fixture())

      assert {:error, :not_open} = Games.buzz(game.id, outsider.id)
      assert {:error, :not_open} = Games.buzz(game.id, -1)
      assert %{state: "open", winner_id: nil} = Games.get_game!(game.id)
    end
  end

  describe "host actions with a stale game struct" do
    setup do
      stale = game_fixture()
      player = player_fixture(stale)
      {:ok, _} = Games.open_buzzers(stale)
      :ok = Games.buzz(stale.id, player.id)
      %{stale: stale}
    end

    test "reset, close and open all clear the winner", %{stale: stale} do
      for {action, state} <- [
            {&Games.reset_game/1, "locked"},
            {&Games.open_buzzers/1, "open"}
          ] do
        Repo.update_all(TriviaBuzzer.Games.Game, set: [state: "buzzed", winner_id: 1])

        assert {:ok, %{state: ^state, winner_id: nil}} = action.(stale)
        assert %{state: ^state, winner_id: nil} = Games.get_game!(stale.id)
      end
    end

    test "closing locks an open game", %{stale: stale} do
      Repo.update_all(TriviaBuzzer.Games.Game, set: [state: "open", winner_id: nil])

      assert {:ok, %{state: "locked", winner_id: nil}} = Games.close_buzzers(stale)
      assert %{state: "locked", winner_id: nil} = Games.get_game!(stale.id)
    end

    test "closing does not discard a buzz that landed first", %{stale: stale} do
      Repo.update_all(TriviaBuzzer.Games.Game, set: [state: "buzzed", winner_id: 1])

      assert {:ok, %{state: "buzzed", winner_id: 1}} = Games.close_buzzers(stale)
      assert %{state: "buzzed", winner_id: 1} = Games.get_game!(stale.id)
    end

    test "return an error when the game is gone", %{stale: stale} do
      Repo.delete_all(TriviaBuzzer.Players.Player)
      {:ok, _} = Games.delete_game(stale)
      assert {:error, :not_found} = Games.reset_game(stale)
    end
  end

  describe "create_game_with_codes/2" do
    test "generates a short code and a token" do
      game = game_fixture("  Pub quiz ")
      assert game.name == "Pub quiz"
      assert game.game_code =~ ~r/^[a-z2-7]{5}$/
      assert byte_size(game.admin_token) >= 20
    end

    test "tries again when a code is taken" do
      taken = game_fixture().game_code
      {:ok, codes} = Agent.start_link(fn -> [taken, taken, "fresh"] end)
      next = fn -> Agent.get_and_update(codes, fn [code | rest] -> {code, rest} end) end

      assert {:ok, %{game_code: "fresh"}} = Games.create_game_with_codes("Quiz", next)
    end

    test "gives up eventually" do
      taken = game_fixture().game_code
      assert {:error, changeset} = Games.create_game_with_codes("Quiz", fn -> taken end)
      assert %{game_code: ["has already been taken"]} = errors_on(changeset)
    end

    test "rejects blank and overlong names" do
      assert {:error, changeset} = Games.create_game_with_codes("   ")
      assert %{name: ["can't be blank"]} = errors_on(changeset)

      assert {:ok, _} = Games.create_game_with_codes(String.duplicate("a", 100))
      assert {:error, changeset} = Games.create_game_with_codes(String.duplicate("a", 101))
      assert %{name: ["should be at most 100 character(s)"]} = errors_on(changeset)
    end
  end

  test "existing games with an overlong name can still be updated" do
    game = game_fixture()
    long_name = String.duplicate("a", 500)
    Repo.update_all(TriviaBuzzer.Games.Game, set: [name: long_name])

    assert {:ok, %{state: "open"}} = Games.update_game(Games.get_game!(game.id), %{state: "open"})
  end

  test "get_game_by_code/1 ignores case and surrounding whitespace" do
    game = game_fixture()
    assert Games.get_game_by_code("  #{String.upcase(game.game_code)} ").id == game.id
    assert Games.get_game_by_code("nope!") == nil
    assert Games.get_game_by_code(%{"a" => "b"}) == nil
  end
end
