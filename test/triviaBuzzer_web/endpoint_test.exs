defmodule TriviaBuzzerWeb.EndpointTest do
  use TriviaBuzzerWeb.ConnCase

  defp csp_directives(conn) do
    [csp] = get_resp_header(conn, "content-security-policy")

    for directive <- String.split(csp, "; "), into: %{} do
      [name | sources] = String.split(directive, " ")
      {name, sources}
    end
  end

  for path <- ["/", "/health"] do
    describe "GET #{path}" do
      test "sets the security headers", %{conn: conn} do
        conn = get(conn, unquote(path))

        assert get_resp_header(conn, "referrer-policy") == ["strict-origin-when-cross-origin"]

        assert get_resp_header(conn, "permissions-policy") ==
                 ["camera=(), microphone=(), geolocation=(), payment=(), usb=()"]
      end

      test "sets a content security policy without unsafe-eval", %{conn: conn} do
        csp = conn |> get(unquote(path)) |> csp_directives()

        refute "'unsafe-eval'" in csp["script-src"]
        assert csp["base-uri"] == ["'self'"]
        assert csp["form-action"] == ["'self'"]
        assert csp["object-src"] == ["'none'"]
        assert csp["frame-ancestors"] == ["'none'"]
      end

      test "sends HSTS only for HTTPS requests", %{conn: conn} do
        assert conn |> get(unquote(path)) |> get_resp_header("strict-transport-security") == []

        for {proto, expected} <- [{"http", []}, {"https", ["max-age=31536000"]}] do
          conn = conn |> put_req_header("x-forwarded-proto", proto) |> get(unquote(path))
          assert get_resp_header(conn, "strict-transport-security") == expected
        end
      end
    end
  end

  test "the content security policy keeps the third-party services the app uses", %{conn: conn} do
    csp = conn |> get("/") |> csp_directives()

    assert "https://static.cloudflareinsights.com" in csp["script-src"]
    assert "https://cloudflareinsights.com" in csp["connect-src"]
    assert "wss:" in csp["connect-src"]
    # Fonts are self-hosted.
    assert csp["font-src"] == ["'self'"]
    assert "https://ko-fi.com" in csp["frame-src"]
  end

  test "inline scripts and styles need a nonce that changes per request", %{conn: conn} do
    [first, second] =
      for _ <- 1..2 do
        csp = conn |> get("/") |> csp_directives()

        refute "'unsafe-inline'" in csp["script-src"]
        refute "'unsafe-inline'" in csp["style-src"]
        refute "'unsafe-eval'" in csp["script-src"]

        assert ["'nonce-" <> _ = nonce] = Enum.filter(csp["script-src"], &(&1 =~ "nonce"))
        assert nonce in csp["style-src"]
        nonce
      end

    assert first != second
  end

  test "static files get the security headers", %{conn: conn} do
    conn = conn |> put_req_header("x-forwarded-proto", "https") |> get("/favicon.svg")

    assert conn.status == 200
    assert get_resp_header(conn, "referrer-policy") == ["strict-origin-when-cross-origin"]
    assert get_resp_header(conn, "strict-transport-security") == ["max-age=31536000"]
  end

  test "the session cookie is SameSite=Lax and HttpOnly", %{conn: conn} do
    conn = get(conn, "/")

    assert [cookie] =
             conn
             |> get_resp_header("set-cookie")
             |> Enum.filter(&String.starts_with?(&1, "_triviaBuzzer_key="))

    assert cookie =~ "SameSite=Lax"
    assert cookie =~ "HttpOnly"
  end
end
