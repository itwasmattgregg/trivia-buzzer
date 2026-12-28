defmodule TriviaBuzzerWeb.HomeLiveTest do
  use TriviaBuzzerWeb.ConnCase

  import Phoenix.LiveViewTest
  import TriviaBuzzer.Fixtures
  alias TriviaBuzzer.{Games, Repo}

  setup %{conn: conn} do
    {:ok, view, _html} = live(conn, "/")
    %{view: view}
  end

  test "joining ignores case and whitespace in the code", %{view: view} do
    game = game_fixture()

    render_submit(view, "join_game", %{"game_code" => " #{String.upcase(game.game_code)} "})
    assert_redirect(view, "/game/#{game.game_code}")
  end

  test "joining an unknown game shows a toast", %{view: view} do
    render_submit(view, "join_game", %{"game_code" => "nope!"})
    assert_push_event(view, "toast", %{message: "Game not found." <> _, type: "danger"})
  end

  test "creating a game redirects to its admin page", %{view: view} do
    view |> form(~s(form[phx-submit="create_game"]), %{"game_name" => "Quiz"}) |> render_submit()

    assert [game] = Games.list_games()
    assert_redirect(view, "/admin/#{game.admin_token}")
  end

  test "creating a game explains what is wrong with the name", %{view: view} do
    assert render_submit(view, "create_game", %{"game_name" => "  "}) =~
             "Please enter a game name"

    assert render_submit(view, "create_game", %{"game_name" => String.duplicate("a", 101)}) =~
             "at most 100 characters"

    assert Repo.aggregate(Games.Game, :count) == 0
  end
end
