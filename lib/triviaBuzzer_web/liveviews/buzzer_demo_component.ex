defmodule TriviaBuzzerWeb.BuzzerDemoComponent do
  @moduledoc """
  A self-contained, single-visitor miniature of a round, shown on the landing
  page. It walks through the real game states (locked -> open -> buzzed) over
  the visitor's own LiveView connection. Nothing is stored or broadcast.
  """
  use TriviaBuzzerWeb, :live_component

  @impl true
  def mount(socket) do
    {:ok, assign(socket, state: "locked")}
  end

  @impl true
  def handle_event("host", _params, socket) do
    next =
      case socket.assigns.state do
        "locked" -> "open"
        _ -> "locked"
      end

    {:noreply, assign(socket, state: next)}
  end

  def handle_event("buzz", _params, %{assigns: %{state: "open"}} = socket) do
    {:noreply, assign(socket, state: "buzzed")}
  end

  def handle_event("buzz", _params, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <div class={"mk-demo__stage is-#{@state}"} id={@id}>
      <div class="mk-panel mk-panel--host">
        <p class="mk-panel__tag">Host screen</p>
        <ul class="mk-lamps" aria-hidden="true">
          <li class={"mk-lamp mk-lamp--locked #{if @state == "locked", do: "is-on"}"}>Locked</li>
          <li class={"mk-lamp mk-lamp--open #{if @state == "open", do: "is-on"}"}>Open</li>
          <li class={"mk-lamp mk-lamp--buzzed #{if @state == "buzzed", do: "is-on"}"}>Buzzed</li>
        </ul>
        <p class="mk-panel__status" role="status" aria-live="polite"><%= host_status(@state) %></p>
        <button type="button" id={"#{@id}-host"} class="mk-btn mk-btn--host" phx-click="host" phx-target={@myself}>
          <%= host_label(@state) %>
        </button>
      </div>

      <div class="mk-panel mk-panel--player">
        <p class="mk-panel__tag">Player phone</p>
        <div class="mk-phone">
          <button
            type="button"
            id={"#{@id}-buzzer"}
            class="mk-buzzer"
            phx-click="buzz"
            phx-target={@myself}
            aria-disabled={if @state == "open", do: "false", else: "true"}
          >
            Buzz!
          </button>
          <p class="mk-phone__status"><%= player_status(@state) %></p>
        </div>
      </div>
    </div>
    """
  end

  defp host_label("locked"), do: "Open buzzers"
  defp host_label("open"), do: "Close buzzers"
  defp host_label("buzzed"), do: "Reset for the next question"

  defp host_status("locked"), do: "Buzzers are locked. Open them when you have read the question."
  defp host_status("open"), do: "Buzzers are open. Waiting for the first press."
  defp host_status("buzzed"), do: "You buzzed first. Every other buzzer is locked out."

  defp player_status("locked"), do: "Locked. Wait for the host."
  defp player_status("open"), do: "Go. First press wins."
  defp player_status("buzzed"), do: "You buzzed first!"
end
