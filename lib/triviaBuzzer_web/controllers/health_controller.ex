defmodule TriviaBuzzerWeb.HealthController do
  use TriviaBuzzerWeb, :controller

  # Healthy means the web server answers and the database can be queried.
  def index(conn, _params) do
    if database_ok?() do
      json(conn, %{status: "ok", timestamp: DateTime.utc_now()})
    else
      conn
      |> put_status(:service_unavailable)
      |> json(%{status: "error", reason: "database unavailable", timestamp: DateTime.utc_now()})
    end
  end

  defp database_ok? do
    match?({:ok, _}, Ecto.Adapters.SQL.query(TriviaBuzzer.Repo, "SELECT 1", [], timeout: 2_000))
  rescue
    _ -> false
  catch
    _, _ -> false
  end
end
