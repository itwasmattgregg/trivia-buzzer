defmodule TriviaBuzzerWeb.LimitsTest do
  use TriviaBuzzerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import TriviaBuzzer.Fixtures

  alias TriviaBuzzer.{Games, Players, RateLimiter, Repo, Teams}

  setup do
    previous = Application.get_env(:trivia_buzzer, RateLimiter)

    Application.put_env(:trivia_buzzer, RateLimiter,
      limits: [create_game: {2, 60_000}, game_lookup_miss: {2, 60_000}]
    )

    RateLimiter.reset()

    on_exit(fn ->
      if previous,
        do: Application.put_env(:trivia_buzzer, RateLimiter, previous),
        else: Application.delete_env(:trivia_buzzer, RateLimiter)

      RateLimiter.reset()
    end)
  end

  test "creating games is limited per client", %{conn: conn} do
    for _ <- 1..2 do
      {:ok, view, _html} = live(conn, "/")
      render_submit(view, "create_game", %{"game_name" => "Quiz"})
      assert_redirect(view)
    end

    {:ok, view, _html} = live(conn, "/")

    assert render_submit(view, "create_game", %{"game_name" => "Quiz"}) =~
             "created a lot of games"

    assert length(Games.list_games()) == 2
  end

  test "wrong codes are limited, correct codes are not counted", %{conn: conn} do
    game = game_fixture()
    {:ok, view, _html} = live(conn, "/")

    for _ <- 1..5 do
      {:ok, view, _html} = live(conn, "/")
      render_submit(view, "join_game", %{"game_code" => game.game_code})
      assert_redirect(view, "/game/#{game.game_code}")
    end

    for _ <- 1..2 do
      render_submit(view, "join_game", %{"game_code" => "wrong"})
      assert_push_event(view, "toast", %{message: "Game not found" <> _})
    end

    render_submit(view, "join_game", %{"game_code" => "wrong"})
    assert_push_event(view, "toast", %{message: "Too many wrong codes" <> _})

    # Once over the limit, even a correct code has to wait.
    render_submit(view, "join_game", %{"game_code" => game.game_code})
    assert_push_event(view, "toast", %{message: "Too many wrong codes" <> _})
  end

  test "guessing game links is limited too", %{conn: conn} do
    for _ <- 1..2 do
      assert conn |> get("/game/zzzzz") |> html_response(200) =~ "Game not found"
    end

    assert conn |> get("/game/zzzzz") |> html_response(200) =~ "Too many attempts"

    game = game_fixture()
    assert conn |> get("/game/#{game.game_code}") |> html_response(200) =~ "Too many attempts"
  end

  test "a game holds at most 200 players", %{conn: conn} do
    game = game_fixture()
    now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)

    rows =
      for n <- 1..200,
          do: %{name: "P#{n}", game_id: game.id, inserted_at: now, updated_at: now}

    Repo.insert_all(Players.Player, rows)

    {:ok, view, _html} = live(conn, "/game/#{game.game_code}")
    html = view |> form("#join-form", %{"player_name" => "Late"}) |> render_submit()

    assert html =~ "This game is full"
    assert Players.count_players_for_game(game.id) == 200
  end

  test "a game holds at most 50 teams", %{conn: conn} do
    game = game_fixture()
    for n <- 1..50, do: team_fixture(game, "Team #{n}")

    {:ok, view, _html} = live(conn, "/admin/#{game.admin_token}")
    assert render_submit(view, "create_team", %{"team_name" => "One more"}) =~ "at most 50 teams"
    assert Teams.count_teams_for_game(game.id) == 50
  end
end
