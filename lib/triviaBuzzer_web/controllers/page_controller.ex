defmodule TriviaBuzzerWeb.PageController do
  use TriviaBuzzerWeb, :controller

  def index(conn, _params) do
    render(conn, "index.html")
  end

  def robots(conn, _params) do
    conn
    |> put_resp_content_type("text/plain")
    |> text(File.read!("priv/static/robots.txt"))
  end

  def sitemap(conn, _params) do
    conn
    |> put_resp_content_type("application/xml")
    |> text(File.read!("priv/static/sitemap.xml"))
  end

  def rick_roll(conn, _params) do
    redirect(conn, external: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")
  end

  def support(conn, _params) do
    conn
    |> put_layout({TriviaBuzzerWeb.LayoutView, :marketing})
    |> assign(:marketing_page, "support")
    |> assign(:page_title, "Support Trivia Buzzer - keep the buzzers free")
    |> assign(
      :page_description,
      "Trivia Buzzer is free and built by one person. Chip in on Ko-fi, share it with your trivia crowd, or report a bug to help keep it running."
    )
    |> assign(:canonical_url, "https://trivia-buzzer.com/support")
    |> render("support.html")
  end
end
