defmodule TriviaBuzzerWeb.PlayerLiveTest do
  use TriviaBuzzerWeb.ConnCase

  import Phoenix.LiveViewTest
  import TriviaBuzzer.Fixtures
  alias TriviaBuzzer.{Games, Players, Teams}

  setup do
    %{game: game_fixture()}
  end

  defp open_game(conn, game) do
    {:ok, view, _html} = live(conn, "/game/#{game.game_code}")
    view
  end

  defp join(conn, game, name) do
    view = open_game(conn, game)
    view |> form("#join-form", %{"player_name" => name}) |> render_submit()
    view
  end

  defp open_buzzers(game) do
    {:ok, _} = Games.open_buzzers(game)
    broadcast(game, {:game_state_changed, "open"})
  end

  defp broadcast(game, message) do
    Phoenix.PubSub.broadcast(TriviaBuzzer.PubSub, "game:#{game.id}", message)
  end

  defp joined?(view), do: has_element?(view, ".player-info")

  describe "joining" do
    test "stores a token instead of the player id", %{conn: conn, game: game} do
      view = join(conn, game, " Ada ")
      code = game.game_code

      assert joined?(view)
      assert_push_event(view, "store_player_token", %{token: token, game_code: ^code} = payload)
      assert_push_event(view, "save_player_name", %{name: "Ada"})
      refute Map.has_key?(payload, :player_id)

      other_view = open_game(conn, game)
      render_hook(other_view, "restore_player", %{"token" => token})
      assert has_element?(other_view, "h3", "Welcome, Ada!")
      assert length(Players.list_players_for_game(game.id)) == 1
    end

    test "accepts the code in uppercase", %{conn: conn, game: game} do
      {:ok, view, _html} = live(conn, "/game/#{String.upcase(game.game_code)}")
      assert has_element?(view, ~s(#player-game-container[data-game-code="#{game.game_code}"]))
    end

    test "submitting twice creates one player", %{conn: conn, game: game} do
      view = join(conn, game, "Ada")
      render_submit(view, "join_game", %{"player_name" => "Ada"})
      assert length(Players.list_players_for_game(game.id)) == 1
    end

    test "explains invalid names", %{conn: conn, game: game} do
      view = open_game(conn, game)
      assert render_submit(view, "join_game", %{"player_name" => " "}) =~ "enter your name"

      assert render_submit(view, "join_game", %{"player_name" => String.duplicate("a", 51)}) =~
               "at most 50 characters"

      render_submit(view, "join_game", %{"player_name" => %{"a" => "b"}})
      refute joined?(view)
    end

    test "a player_name in the link only pre-fills the name", %{conn: conn, game: game} do
      path = "/game/#{game.game_code}?player_name=Ada"

      html = conn |> get(path) |> html_response(200)
      assert html =~ ~s(value="Ada")

      {:ok, view, html} = live(conn, path)
      assert html =~ ~s(value="Ada")
      refute joined?(view)
      assert Players.list_players_for_game(game.id) == []

      view |> form("#join-form") |> render_submit()
      assert joined?(view)
      assert [%{name: "Ada"}] = Players.list_players_for_game(game.id)
    end
  end

  describe "restoring a player" do
    setup %{game: game} do
      %{player: player_fixture(game)}
    end

    defp token(id, opts \\ []) do
      Phoenix.Token.sign(TriviaBuzzerWeb.Endpoint, "player session", id, opts)
    end

    defp assert_not_restored(conn, game, payload) do
      view = open_game(conn, game)
      render_hook(view, "restore_player", payload)
      refute joined?(view)
      view
    end

    test "never works with a raw id", %{conn: conn, game: game, player: player} do
      assert_not_restored(conn, game, %{"player_id" => "#{player.id}"})
      assert_not_restored(conn, game, %{"player_id" => player.id})

      {:ok, view, _html} = live(conn, "/game/#{game.game_code}?stored_player_id=#{player.id}")

      refute joined?(view)
    end

    test "rejects invalid tokens and clears them", %{conn: conn, game: game, player: player} do
      code = game.game_code
      two_days_ago = System.system_time(:second) - 172_801
      removed = player_fixture(game, "Gone")
      {:ok, _} = Players.delete_player(removed)

      tokens = [
        "#{player.id}",
        player.id,
        nil,
        "forged",
        Phoenix.Token.sign(TriviaBuzzerWeb.Endpoint, "other salt", player.id),
        token(player.id, signed_at: two_days_ago),
        token(player_fixture(game_fixture()).id),
        token(removed.id)
      ]

      for token <- tokens do
        view = assert_not_restored(conn, game, %{"token" => token})
        assert_push_event(view, "clear_player_token", %{game_code: ^code})
      end
    end

    test "does not swap a player who already joined", %{conn: conn, game: game, player: player} do
      view = join(conn, game, "Bob")
      render_hook(view, "restore_player", %{"token" => token(player.id)})
      assert has_element?(view, "h3", "Welcome, Bob!")
    end
  end

  describe "buzzing" do
    test "first buzz wins on every screen, with no host connected", %{conn: conn, game: game} do
      ada = join(conn, game, "Ada")
      bob = join(conn, game, "Bob")
      open_buzzers(game)

      ada |> element(".buzzer-button") |> render_click()
      render_click(bob, "click_buzzer", %{})

      assert has_element?(ada, ".winner-message", "You buzzed first!")
      refute has_element?(bob, ".winner-message")
      assert has_element?(bob, ".winner-banner", "Ada buzzed first!")

      winner = Enum.find(Players.list_players_for_game(game.id), &(&1.name == "Ada"))
      assert %{state: "buzzed", winner_id: winner_id} = Games.get_game!(game.id)
      assert winner_id == winner.id
    end

    test "a slower player sees the real winner", %{conn: conn, game: game} do
      rival = player_fixture(game, "Rival")
      view = join(conn, game, "Ada")
      open_buzzers(game)

      # The rival has won, but the message has not reached this view yet.
      :ok = Games.buzz(game.id, rival.id)
      view |> element(".buzzer-button") |> render_click()

      assert has_element?(view, ".winner-banner", "Rival buzzed first!")
      refute has_element?(view, ".winner-message")
      assert Games.get_game!(game.id).winner_id == rival.id
    end

    test "shows the not-found page when the game was deleted", %{conn: conn, game: game} do
      view = join(conn, game, "Ada")
      open_buzzers(game)
      {:ok, _} = Games.delete_game(game)

      view |> element(".buzzer-button") |> render_click()
      broadcast(game, {:game_state_changed, "locked"})
      assert has_element?(view, ".not-found")
    end

    test "is refused while locked", %{conn: conn, game: game} do
      view = join(conn, game, "Ada")
      assert render_click(view, "click_buzzer", %{}) =~ "Buzzers are not open"
      assert Games.get_game!(game.id).state == "locked"
    end

    test "the winner and their team show after a reload until the reset", ctx do
      %{conn: conn, game: game} = ctx
      winner = player_fixture(game, "Winner")
      team = team_fixture(game)
      {:ok, _} = Teams.join_team(game.id, winner.id, team.id)
      {:ok, _} = Games.open_buzzers(game)
      :ok = Games.buzz(game.id, winner.id)

      view = join(conn, game, "Ada")
      assert has_element?(view, ".winner-banner", "Winner buzzed first!")
      assert has_element?(view, ".team-box.team-winner", "Red")

      {:ok, _} = Games.reset_game(game)
      broadcast(game, {:game_state_changed, "locked"})
      refute has_element?(view, ".winner-banner")
      refute has_element?(view, ".team-winner")
    end
  end

  describe "teams" do
    test "can be joined and left with buttons while locked", %{conn: conn, game: game} do
      team_fixture(game)
      view = join(conn, game, "Ada")

      view |> element("button.team-join-btn", "Join team") |> render_click()
      assert has_element?(view, ".team-current .team-current-badge", "Your team")
      refute has_element?(view, ".team-join-btn")

      view |> element("button", "Leave Current Team") |> render_click()
      refute has_element?(view, ".team-current")
    end

    test "cannot be switched while the buzzers are open", %{conn: conn, game: game} do
      team = team_fixture(game)
      view = join(conn, game, "Ada")
      open_buzzers(game)

      refute has_element?(view, ".team-join-btn")

      assert render_click(view, "join_team", %{"team_id" => "#{team.id}"}) =~
               "only allowed when buzzers are locked"

      assert [%{players: []}] = Teams.list_teams_for_game(game.id)
    end

    test "of other games and junk ids are refused", %{conn: conn, game: game} do
      other_game = game_fixture()
      other_team = team_fixture(other_game)
      view = join(conn, game, "Ada")

      for id <- ["#{other_team.id}", "junk", "99999999999999999999999", nil, %{"a" => "b"}] do
        assert render_click(view, "join_team", %{"team_id" => id}) =~ "Failed to join team"
      end

      render_click(view, "join_team", %{})
      assert [%{players: []}] = Teams.list_teams_for_game(other_game.id)
    end
  end

  test "a removed player is sent back to the join form", %{conn: conn, game: game} do
    view = join(conn, game, "Ada")
    [player] = Players.list_players_for_game(game.id)
    {:ok, host, _html} = live(conn, "/admin/#{game.admin_token}")
    render_click(host, "delete_player", %{"player_id" => "#{player.id}"})

    code = game.game_code
    assert has_element?(view, "#join-form")
    assert_push_event(view, "clear_player_token", %{game_code: ^code})
  end

  test "events before joining and unknown messages do not crash", %{conn: conn, game: game} do
    view = open_game(conn, game)

    for event <- ["click_buzzer", "leave_team", "join_team", "restore_player", "unknown"] do
      render_click(view, event, %{"team_id" => "1"})
    end

    send(view.pid, :unexpected)
    assert has_element?(view, "#join-form")
  end

  test "an unknown game shows a not-found page that ignores events", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/game/nope!?player_name=Ada")

    assert has_element?(view, ".glass-card.not-found", "find a game with code nope!")
    assert has_element?(view, ~s(.not-found a.btn-primary[href="/"]))
    refute has_element?(view, "form")

    for event <- ["join_game", "click_buzzer", "join_team", "leave_team", "restore_player"] do
      render_click(view, event, %{"player_name" => "Ada", "team_id" => "1", "token" => "x"})
    end

    assert has_element?(view, ".not-found")
  end
end
