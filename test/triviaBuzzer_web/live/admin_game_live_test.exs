defmodule TriviaBuzzerWeb.AdminGameLiveTest do
  use TriviaBuzzerWeb.ConnCase

  import Phoenix.LiveViewTest
  import TriviaBuzzer.Fixtures
  alias TriviaBuzzer.{Games, Players, Teams}

  setup %{conn: conn} do
    game = game_fixture()
    player = player_fixture(game)
    {:ok, view, _html} = live(conn, "/admin/#{game.admin_token}")
    %{game: game, player: player, view: view}
  end

  test "survives creating and deleting teams", %{game: game, view: view} do
    view |> form(".team-form", %{"team_name" => "Red"}) |> render_submit()
    assert has_element?(view, ".team-item h4", "Red")

    view |> element(~s(button[aria-label="Delete team Red"])) |> render_click()
    refute has_element?(view, ".team-item")
    assert Teams.list_teams_for_game(game.id) == []
  end

  test "explains why a team could not be created", %{game: game, view: view} do
    team_fixture(game, "Red")
    assert render_submit(view, "create_team", %{"team_name" => "Red"}) =~ "already exists"
    assert render_submit(view, "create_team", %{"team_name" => " "}) =~ "enter a team name"
  end

  test "shows a player joining a team", %{conn: conn, game: game, view: view} do
    team = team_fixture(game)
    {:ok, player_view, _html} = live(conn, "/game/#{game.game_code}")
    render_submit(player_view, "join_game", %{"player_name" => "Bob"})
    render_click(player_view, "join_team", %{"team_id" => "#{team.id}"})

    assert has_element?(view, ".team-member", "Bob")
    assert ["Ada", "Bob"] = player_names(view)
  end

  test "removing a player also removes them from their team", ctx do
    %{conn: conn, game: game, player: player, view: view} = ctx
    team = team_fixture(game)
    {:ok, _} = Teams.join_team(game.id, player.id, team.id)
    send(view.pid, {:team_updated})
    assert has_element?(view, ".team-member", "Ada")

    {:ok, other_view, _html} = live(conn, "/game/#{game.game_code}")
    render_submit(other_view, "join_game", %{"player_name" => "Bob"})
    assert has_element?(other_view, ".team-member", "Ada")

    view |> element(~s(button[aria-label="Remove player Ada"])) |> render_click()

    refute has_element?(view, ".team-member", "Ada")
    refute has_element?(other_view, ".team-member", "Ada")
    assert ["Bob"] = player_names(view)
  end

  test "cannot remove a player of another game", %{view: view} do
    outsider = player_fixture(game_fixture(), "Eve")

    assert render_click(view, "delete_player", %{"player_id" => "#{outsider.id}"}) =~
             "Failed to remove player"

    assert Players.get_player(outsider.id)
  end

  test "changes points by the offered steps only", %{game: game, view: view} do
    team = team_fixture(game)
    send(view.pid, {:team_updated})
    view |> element(~s(button[aria-label="Add 5 points to Red"])) |> render_click()
    view |> element(~s(button[aria-label="Subtract 1 point from Red"])) |> render_click()
    assert Teams.get_team!(team.id).points == 4

    for points <- ["0", "-5", "1000", "junk", "5x", nil, %{}],
        event <- ["add_points", "subtract_points"] do
      render_click(view, event, %{"team_id" => "#{team.id}", "points" => points})
    end

    assert Teams.get_team!(team.id).points == 4
  end

  test "survives junk input", %{view: view} do
    for id <- ["junk", "", "-1", "99999999999999999999999", nil, %{"a" => "b"}] do
      render_click(view, "delete_player", %{"player_id" => id})
      render_click(view, "delete_team", %{"team_id" => id})
      render_click(view, "add_points", %{"team_id" => id, "points" => "1"})
    end

    render_click(view, "delete_player", %{})
    render_click(view, "no_such_event", %{})
    send(view.pid, :unexpected)
    assert render(view) =~ "Players (1)"
  end

  test "reset clears the winner", %{game: game, player: player, view: view} do
    view |> element("button", "Open Buzzers") |> render_click()
    :ok = Games.buzz(game.id, player.id)
    send(view.pid, {:buzzer_clicked, player})
    assert has_element?(view, "[role=status] .winner-name", "Ada")

    view |> element("button", "Reset Game") |> render_click()
    refute has_element?(view, ".winner-name")
    assert %{state: "locked", winner_id: nil} = Games.get_game!(game.id)
  end

  test "a second host tab follows along", %{conn: conn, game: game, player: player, view: view} do
    {:ok, other_tab, _html} = live(conn, "/admin/#{game.admin_token}")
    view |> element("button", "Open Buzzers") |> render_click()
    assert has_element?(other_tab, "button", "Close Buzzers")

    send(other_tab.pid, {:buzzer_clicked, player})
    assert has_element?(other_tab, ".winner-name", "Ada")
    view |> element("button", "Close Buzzers") |> render_click()
    refute has_element?(other_tab, ".winner-name")
  end

  test "the share link uses the address the host is visiting", %{game: game} do
    conn = %{build_conn() | host: "quiz.example.com"}
    {:ok, view, html} = live(conn, "/admin/#{game.admin_token}")
    url = "http://quiz.example.com/game/#{game.game_code}"

    assert has_element?(view, ~s(button[phx-click="copy_link"][data-link="#{url}"]))
    assert has_element?(view, ~s(.share-link input[value="#{url}"]))
    refute html =~ "localhost"
  end

  test "the share link keeps scheme and port", %{game: game} do
    share_url = fn uri ->
      socket = %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}, game: game}}
      {:noreply, socket} = TriviaBuzzerWeb.AdminGameLive.handle_params(%{}, uri, socket)
      socket.assigns.share_url
    end

    path = "/game/#{game.game_code}"
    assert share_url.("https://quiz.example.com/admin/x") == "https://quiz.example.com" <> path
    assert share_url.("http://localhost:4000/admin/x?a=b") == "http://localhost:4000" <> path
  end

  test "an unknown admin token shows an error and ignores events", %{conn: conn} do
    {:ok, view, html} = live(conn, "/admin/unknown")
    assert html =~ "Game not found"

    render_click(view, "open_buzzers", %{})
    render_click(view, "create_team", %{"team_name" => "Red"})
    assert render(view) =~ "Game not found"
  end

  defp player_names(view) do
    view |> render() |> Floki.parse_document!() |> Floki.find(".player-name") |> texts()
  end

  defp texts(nodes), do: Enum.map(nodes, &Floki.text/1)
end
