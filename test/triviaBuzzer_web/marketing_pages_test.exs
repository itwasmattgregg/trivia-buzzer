defmodule TriviaBuzzerWeb.MarketingPagesTest do
  use TriviaBuzzerWeb.ConnCase

  import Phoenix.LiveViewTest

  describe "GET /" do
    test "keeps the title, structured data and both game forms", %{conn: conn} do
      html = conn |> get("/") |> html_response(200)

      assert html =~ "<title>Trivia Buzzer"
      assert html =~ ~s(<link rel="canonical" href="https://trivia-buzzer.com">)
      assert html =~ ~s(application/ld+json)
      assert html =~ ~s("@type": "WebApplication")

      doc = Floki.parse_document!(html)
      assert [_] = Floki.find(doc, ~s(form[phx-submit="join_game"] input[name="game_code"]))
      assert [_] = Floki.find(doc, ~s(form[phx-submit="create_game"] input[name="game_name"]))
      assert [_] = Floki.find(doc, "main#main-content")
      assert [_] = Floki.find(doc, "h1")
      assert [_ | _] = Floki.find(doc, ~s(a[href="/support"]))
      assert [_] = Floki.find(doc, ~s(link[rel="stylesheet"][href^="/assets/marketing.css"]))
    end

    test "every form control has a label", %{conn: conn} do
      doc = conn |> get("/") |> html_response(200) |> Floki.parse_document!()

      for id <- ["game_code", "game_name"] do
        assert [_] = Floki.find(doc, ~s(label[for="#{id}"]))
      end
    end

    test "creating a game still redirects to the host screen", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/")

      assert {:error, {:redirect, %{to: "/admin/" <> _token}}} =
               view
               |> form(~s(form[phx-submit="create_game"]), %{"game_name" => "Quiz night"})
               |> render_submit()
    end

    test "the demo walks through locked, open and buzzed", %{conn: conn} do
      {:ok, view, html} = live(conn, "/")
      assert html =~ "is-locked"

      # buzzing while locked does nothing
      assert view |> element("#buzzer-demo-buzzer") |> render_click() =~ "is-locked"

      assert view |> element("#buzzer-demo-host") |> render_click() =~ "is-open"
      assert view |> element("#buzzer-demo-buzzer") |> render_click() =~ "is-buzzed"
      assert render(view) =~ "You buzzed first"
      assert view |> element("#buzzer-demo-host") |> render_click() =~ "is-locked"
    end
  end

  describe "GET /support" do
    test "has its own title, description and canonical URL", %{conn: conn} do
      html = conn |> get("/support") |> html_response(200)

      assert html =~ "<title>Support Trivia Buzzer"
      assert html =~ ~s(<link rel="canonical" href="https://trivia-buzzer.com/support">)
    end

    test "keeps the Ko-fi embed and the contact links", %{conn: conn} do
      doc = conn |> get("/support") |> html_response(200) |> Floki.parse_document!()

      assert [iframe] = Floki.find(doc, "iframe#kofiframe")

      assert Floki.attribute(iframe, "src") == [
               "https://ko-fi.com/itwasmattgregg/?hidefeed=true&widget=true&embed=true&preview=true"
             ]

      assert Floki.attribute(iframe, "title") != [""]
      assert [_] = Floki.find(doc, ~s(a[href="https://github.com/itwasmattgregg/trivia-buzzer"]))
      assert [_] = Floki.find(doc, ~s(a[href="mailto:matt@codegregg.com"]))
      assert [_ | _] = Floki.find(doc, ~s(a[href="/"]))
      assert [_] = Floki.find(doc, "main#main-content")
      assert [_] = Floki.find(doc, "h1")
    end
  end
end
