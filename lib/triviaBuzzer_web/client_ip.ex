defmodule TriviaBuzzerWeb.ClientIP do
  @moduledoc """
  Works out the address of the client behind the proxies in front of the app,
  for rate limiting.

  Every trusted proxy appends the address it received the request from to
  `x-forwarded-for`, so with N trusted proxies the client is the Nth entry
  from the right. Anything further left was sent by the client itself and
  cannot be trusted. N is `config :trivia_buzzer, :trusted_proxy_hops`
  (`TRUSTED_PROXY_HOPS` in production): 1 behind Fly.io alone, 2 with
  Cloudflare in front of Fly.io, 0 when clients connect directly.
  """

  @doc """
  Returns the client address of a LiveView socket as a string. Works in both
  the static render and the connected mount.
  """
  def from_socket(socket) do
    forwarded =
      case Phoenix.LiveView.get_connect_info(socket, :x_headers) do
        headers when is_list(headers) ->
          for {"x-forwarded-for", value} <- headers, do: value

        _ ->
          []
      end

    peer =
      case Phoenix.LiveView.get_connect_info(socket, :peer_data) do
        %{address: address} -> address |> :inet.ntoa() |> to_string()
        _ -> "unknown"
      end

    resolve(forwarded, peer, Application.get_env(:trivia_buzzer, :trusted_proxy_hops, 0))
  end

  @doc false
  def resolve(_forwarded_headers, peer, hops) when hops <= 0, do: peer

  def resolve(forwarded_headers, peer, hops) do
    entries =
      forwarded_headers
      |> Enum.flat_map(&String.split(&1, ","))
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))

    # Fewer entries than proxies means a proxy is missing from the chain; use
    # the oldest entry we have rather than guessing.
    case Enum.at(Enum.reverse(entries), hops - 1) || List.first(entries) do
      nil -> peer
      address -> String.slice(address, 0, 64)
    end
  end
end
