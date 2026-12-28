defmodule TriviaBuzzerWeb.HealthControllerTest do
  use TriviaBuzzerWeb.ConnCase

  # Fly.io's health check is plain HTTP without x-forwarded-proto and must not be redirected.
  test "GET /health returns 200 JSON over plain HTTP", %{conn: conn} do
    conn = get(conn, "/health")

    assert conn.scheme == :http
    assert %{"status" => "ok", "timestamp" => _} = json_response(conn, 200)
  end
end
