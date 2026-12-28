defmodule TriviaBuzzerWeb.Endpoint do
  use Phoenix.Endpoint, otp_app: :trivia_buzzer

  # The session will be stored in the cookie and signed,
  # this means its contents can be read but not tampered with.
  # Set :encryption_salt if you would also like to encrypt it.
  @session_options [
    store: :cookie,
    key: "_triviaBuzzer_key",
    signing_salt: "Mqs8EwNl",
    same_site: "Lax"
  ]

  socket "/live", Phoenix.LiveView.Socket, websocket: [connect_info: [session: @session_options]]

  # Runs before Plug.Static so that static files get these headers too.
  plug :put_security_headers

  # Serve at "/" the static files from "priv/static" directory.
  #
  # You should set gzip to true if you are running phx.digest
  # when deploying your static files in production.
  plug Plug.Static,
    at: "/",
    from: :trivia_buzzer,
    gzip: false,
    only: ~w(assets fonts images favicon.ico favicon.svg robots.txt sitemap.xml og-image.svg)

  # Code reloading can be explicitly enabled under the
  # :code_reloader configuration of your endpoint.
  if code_reloading? do
    socket "/phoenix/live_reload/socket", Phoenix.LiveReloader.Socket
    plug Phoenix.LiveReloader
    plug Phoenix.CodeReloader
    plug Phoenix.Ecto.CheckRepoStatus, otp_app: :trivia_buzzer
  end

  plug Phoenix.LiveDashboard.RequestLogger,
    param_key: "request_logger",
    cookie_key: "request_logger"

  plug Plug.RequestId
  plug Plug.Telemetry, event_prefix: [:phoenix, :endpoint]

  # No multipart parser: the app has no file uploads, and leaving it out keeps
  # anonymous requests away from the multipart parsing code.
  plug Plug.Parsers,
    parsers: [:urlencoded, :json],
    pass: ["*/*"],
    json_decoder: Phoenix.json_library()

  plug Plug.MethodOverride
  plug Plug.Head

  # Kept separate from put_security_headers, and after Phoenix.LiveReloader, because
  # frame-ancestors 'none' would block the iframe that live reload uses in development.
  plug :put_content_security_policy

  plug Plug.Session, @session_options
  plug TriviaBuzzerWeb.Router

  defp put_security_headers(conn, _opts) do
    conn
    # Admin pages have the host's secret token in the URL path, so never send the
    # path to other sites.
    |> Plug.Conn.put_resp_header("referrer-policy", "strict-origin-when-cross-origin")
    |> Plug.Conn.put_resp_header(
      "permissions-policy",
      "camera=(), microphone=(), geolocation=(), payment=(), usb=()"
    )
    |> put_strict_transport_security()
  end

  # Fly.io terminates TLS and forwards plain HTTP, so HTTPS requests are recognised by
  # x-forwarded-proto. Plain HTTP requests (the /health check, local runs) are served
  # as they are; redirecting to HTTPS is done by Fly (force_https in fly.toml).
  defp put_strict_transport_security(conn) do
    if conn.scheme == :https or "https" in Plug.Conn.get_req_header(conn, "x-forwarded-proto") do
      Plug.Conn.put_resp_header(conn, "strict-transport-security", "max-age=31536000")
    else
      conn
    end
  end

  defp put_content_security_policy(conn, _opts) do
    csp = [
      "default-src 'self'",
      # Allow Cloudflare Web Analytics scripts
      "script-src 'self' 'unsafe-inline' https://static.cloudflareinsights.com",
      "style-src 'self' 'unsafe-inline' https://fonts.googleapis.com",
      "font-src 'self' https://fonts.gstatic.com",
      "img-src 'self' data: https:",
      # Allow embedding Ko-fi widget iframe
      "frame-src 'self' https://ko-fi.com https://*.ko-fi.com",
      # Allow connections to Cloudflare analytics endpoints. ws:/wss: are listed because
      # older Safari versions do not match 'self' to the LiveView websocket.
      "connect-src 'self' wss: ws: https://cloudflareinsights.com https://*.cloudflareinsights.com",
      "base-uri 'self'",
      "form-action 'self'",
      "object-src 'none'",
      "frame-ancestors 'none'"
    ] |> Enum.join("; ")

    Plug.Conn.put_resp_header(conn, "content-security-policy", csp)
  end
end
