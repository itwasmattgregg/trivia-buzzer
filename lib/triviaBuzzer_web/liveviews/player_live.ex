defmodule TriviaBuzzerWeb.PlayerLive do
  use TriviaBuzzerWeb, :live_view

  alias TriviaBuzzer.{Games, Players, RateLimiter, Teams}
  alias TriviaBuzzerWeb.ClientIP
  alias Phoenix.PubSub

  # Signs the token a browser keeps to get its player back after a reload.
  @token_salt "player session"
  @token_max_age 172_800

  # A cap on how many players one game can hold.
  @max_players 200

  # SQLite's largest integer; anything above it cannot be a real id.
  @max_id 9_223_372_036_854_775_807

  @impl true
  def mount(%{"game_code" => game_code} = params, _session, socket) do
    socket =
      assign(socket,
        game: nil,
        player: nil,
        winner: nil,
        teams: [],
        rate_limited: false,
        game_code: Games.normalize_game_code(game_code),
        player_name: player_name_param(params)
      )

    ip = ClientIP.from_socket(socket)

    case lookup_game(game_code, ip) do
      {:error, :rate_limited} ->
        {:ok, assign(socket, rate_limited: true)}

      nil ->
        # Wrong codes count towards a per-client limit, so codes cannot be
        # guessed in bulk. Counted once per visit, on the plain page request.
        unless connected?(socket), do: RateLimiter.hit(:game_lookup_miss, ip)
        {:ok, socket}

      game ->
        # Subscribe before loading the rest, so no change slips in between.
        if connected?(socket), do: PubSub.subscribe(TriviaBuzzer.PubSub, "game:#{game.id}")
        socket = socket |> assign_game(Games.get_game(game.id)) |> reload_teams()
        {:ok, socket}
    end
  end

  # Without a game there is nothing to join; only forget a leftover player token.
  @impl true
  def handle_event("restore_player", _params, %{assigns: %{game: nil}} = socket) do
    {:noreply, clear_player_token(socket)}
  end

  @impl true
  def handle_event(_event, _params, %{assigns: %{game: nil}} = socket), do: {:noreply, socket}

  # Already joined, e.g. the form was submitted twice.
  @impl true
  def handle_event("join_game", _params, %{assigns: %{player: %{}}} = socket) do
    {:noreply, socket}
  end

  @impl true
  def handle_event("join_game", %{"player_name" => name}, socket) do
    {:noreply, join_game(socket, name)}
  end

  @impl true
  def handle_event("restore_player", %{"token" => token}, %{assigns: %{player: nil}} = socket) do
    case player_from_token(token, socket.assigns.game.id) do
      nil -> {:noreply, clear_player_token(socket)}
      player -> {:noreply, assign(socket, player: player, player_name: player.name)}
    end
  end

  @impl true
  def handle_event("click_buzzer", _params, socket) do
    %{game: game, player: player} = socket.assigns

    cond do
      is_nil(player) ->
        {:noreply, put_flash(socket, :error, "You must join the game first")}

      game.state != "open" ->
        {:noreply, put_flash(socket, :error, "Buzzers are not open")}

      true ->
        case Games.buzz(game.id, player.id) do
          :ok ->
            broadcast(socket, {:buzzer_clicked, player})
            {:noreply, assign_winner(socket, player)}

          {:error, :not_open} ->
            # Someone else was faster, or the host closed the buzzers.
            {:noreply, assign_game(socket, Games.get_game(game.id))}
        end
    end
  end

  @impl true
  def handle_event("join_team", %{"team_id" => team_id}, socket) do
    %{game: game, player: player} = socket.assigns

    cond do
      is_nil(player) ->
        {:noreply, put_flash(socket, :error, "You must join the game first")}

      game.state != "locked" ->
        {:noreply,
         put_flash(socket, :error, "Team switching is only allowed when buzzers are locked")}

      true ->
        with {:ok, team_id} <- parse_id(team_id),
             {:ok, _membership} <- Teams.join_team(game.id, player.id, team_id) do
          broadcast(socket, {:team_updated})
          {:noreply, reload_teams(socket)}
        else
          _ -> {:noreply, put_flash(socket, :error, "Failed to join team")}
        end
    end
  end

  @impl true
  def handle_event("leave_team", _params, socket) do
    cond do
      is_nil(socket.assigns.player) ->
        {:noreply, put_flash(socket, :error, "You must join the game first")}

      socket.assigns.game.state != "locked" ->
        {:noreply,
         put_flash(socket, :error, "Team switching is only allowed when buzzers are locked")}

      true ->
        case Teams.leave_team(socket.assigns.player.id) do
          {:ok, _} ->
            broadcast(socket, {:team_updated})
            {:noreply, reload_teams(socket)}

          {:error, _changeset} ->
            {:noreply, put_flash(socket, :error, "Failed to leave team")}
        end
    end
  end

  # Unknown events and malformed payloads must not crash the player's view. This
  # also ignores the raw player ids that older browsers may still have stored.
  @impl true
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  # The game was deleted while this view was open.
  @impl true
  def handle_info(_message, %{assigns: %{game: nil}} = socket), do: {:noreply, socket}

  @impl true
  def handle_info({:game_state_changed, state}, socket) do
    game = socket.assigns.game

    if state == "buzzed" do
      {:noreply, assign(socket, game: %{game | state: state})}
    else
      {:noreply, assign(socket, game: %{game | state: state, winner_id: nil}, winner: nil)}
    end
  end

  @impl true
  def handle_info({:buzzer_clicked, winner}, socket) do
    {:noreply, assign_winner(socket, winner)}
  end

  @impl true
  def handle_info({:player_removed, player_id}, socket) do
    socket = reload_teams(socket)

    # If this player was removed, kick them back to join game state
    if socket.assigns.player && socket.assigns.player.id == player_id do
      {:noreply,
       socket
       |> assign(player: nil, player_name: "")
       |> put_flash(:info, "You have been removed from the game")
       |> clear_player_token()}
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_info({:team_created, _team}, socket), do: {:noreply, reload_teams(socket)}

  @impl true
  def handle_info({:team_deleted, _team_id}, socket), do: {:noreply, reload_teams(socket)}

  @impl true
  def handle_info({:team_updated}, socket), do: {:noreply, reload_teams(socket)}

  @impl true
  def handle_info({:team_points_updated, updated_team}, socket) do
    # Only the points are taken over: the sender's member list may be out of date.
    updated_teams =
      Enum.map(socket.assigns.teams, fn team ->
        if team.id == updated_team.id, do: %{team | points: updated_team.points}, else: team
      end)

    {:noreply, assign(socket, teams: updated_teams)}
  end

  # Everything else, such as another player joining, needs no change here.
  @impl true
  def handle_info(_message, socket), do: {:noreply, socket}

  defp broadcast(socket, message) do
    PubSub.broadcast(TriviaBuzzer.PubSub, "game:#{socket.assigns.game.id}", message)
  end

  defp reload_teams(%{assigns: %{game: nil}} = socket), do: assign(socket, teams: [])

  defp reload_teams(socket) do
    assign(socket, teams: Teams.list_teams_for_game(socket.assigns.game.id))
  end

  # Takes over a freshly loaded game, or nil if it has been deleted meanwhile.
  defp assign_game(socket, nil), do: assign(socket, game: nil, player: nil, winner: nil)

  defp assign_game(socket, game) do
    winner =
      if game.state == "buzzed" && game.winner_id,
        do: Players.get_player_in_game(game.id, game.winner_id)

    assign(socket, game: game, winner: winner)
  end

  defp assign_winner(socket, winner) do
    updated_game = %{socket.assigns.game | state: "buzzed", winner_id: winner.id}
    assign(socket, game: updated_game, winner: winner)
  end

  defp lookup_game(game_code, ip) do
    with :ok <- RateLimiter.check(:game_lookup_miss, ip) do
      Games.get_game_by_code(game_code)
    end
  end

  defp create_player(game_id, name) do
    if Players.count_players_for_game(game_id) >= @max_players do
      {:error, :game_full}
    else
      Players.create_player(%{name: name, game_id: game_id})
    end
  end

  defp join_game(socket, name) do
    case create_player(socket.assigns.game.id, name) do
      {:error, :game_full} ->
        put_flash(socket, :error, "This game is full (#{@max_players} players).")

      {:ok, player} ->
        broadcast(socket, {:player_joined, player})
        token = Phoenix.Token.sign(TriviaBuzzerWeb.Endpoint, @token_salt, player.id)

        socket
        |> assign(player: player, player_name: player.name)
        |> push_event("store_player_token", %{token: token, game_code: socket.assigns.game_code})
        |> push_event("save_player_name", %{name: player.name})

      {:error, changeset} ->
        put_flash(socket, :error, join_game_error(changeset))
    end
  end

  defp join_game_error(changeset) do
    case changeset.errors[:name] do
      {_message, opts} ->
        case opts[:validation] do
          :required -> "Please enter your name"
          :length -> "Names can be at most 50 characters long"
          _ -> "Failed to join game"
        end

      nil ->
        "Failed to join game"
    end
  end

  defp player_name_param(%{"player_name" => name}) when is_binary(name), do: String.trim(name)
  defp player_name_param(_params), do: ""

  # The token proves which player this browser joined as. A bare id never does.
  defp player_from_token(token, game_id) when is_binary(token) do
    opts = [max_age: @token_max_age]

    case Phoenix.Token.verify(TriviaBuzzerWeb.Endpoint, @token_salt, token, opts) do
      {:ok, player_id} -> Players.get_player_in_game(game_id, player_id)
      {:error, _reason} -> nil
    end
  end

  defp player_from_token(_token, _game_id), do: nil

  defp clear_player_token(socket) do
    push_event(socket, "clear_player_token", %{game_code: socket.assigns.game_code})
  end

  defp parse_id(value) when is_binary(value) do
    case Integer.parse(value) do
      {id, ""} when id in 1..@max_id -> {:ok, id}
      _ -> :error
    end
  end

  defp parse_id(_value), do: :error

  # Helper function to check if a player is in a team
  defp is_player_in_team?(nil, _team), do: false
  defp is_player_in_team?(_player, nil), do: false

  defp is_player_in_team?(player, team) do
    Enum.any?(team.players, &(&1.id == player.id))
  end

  # Helper function to check if a player is in any team
  defp player_in_any_team?(player, teams) do
    Enum.any?(teams, &is_player_in_team?(player, &1))
  end

  defp team_box_class(game, player, winner, team) do
    [
      "team-box",
      is_player_in_team?(player, team) && "team-current",
      is_player_in_team?(winner, team) && "team-winner",
      game.state != "locked" && "team-disabled"
    ]
    |> Enum.filter(& &1)
    |> Enum.join(" ")
  end

  defp points_label(1), do: "1 point"
  defp points_label(points), do: "#{points} points"

  @impl true
  def render(assigns) do
    ~H"""
    <div id="player-game-container" class="container" phx-hook="PlayerGame" data-game-code={@game_code}>
      <div class="hero">
        <div class="hero-content">
          <h1 class="hero-title">Trivia Buzzer</h1>
        </div>
      </div>
      
      <%= if @game do %>
        <%= if @player do %>
          <div class="game-info">
            <h2><%= @game.name %></h2>
            <div class="game-details">
              <div class="detail-item">
                <strong>Game Code:</strong> 
                <span class="game-code"><%= @game.game_code %></span>
              </div>
              <div class="detail-item">
                <strong>Status:</strong> 
                <span class={"status-badge status-#{@game.state}"}>
                  <%= String.capitalize(@game.state) %>
                </span>
              </div>
            </div>
          </div>
          <div class="player-info">
            <div class="glass-card">
              <h3>Welcome, <%= @player.name %>!</h3>
              
              <div role="status" aria-live="polite">
                <%= if @game.state == "open" do %>
                  <div class="game-controls">
                    <button 
                      type="button"
                      phx-click="click_buzzer" 
                      class="buzzer-button"
                      disabled={@game.state != "open"}
                    >
                      BUZZ!
                    </button>
                  </div>
                <% else %>
                  <div class="game-status">
                    <%= if @game.state == "locked" do %>
                      <p>Buzzers are locked. Waiting for admin to open them.</p>
                    <% else %>
                      <%= if @winner do %>
                        <p class="winner-banner"><%= @winner.name %> buzzed first!</p>
                      <% else %>
                        <p>Buzzers are closed. Someone already buzzed!</p>
                      <% end %>
                      <%= if @game.winner_id == @player.id do %>
                        <p class="winner-message">You buzzed first!</p>
                      <% end %>
                    <% end %>
                  </div>
                <% end %>
              </div>
            </div>
          </div>

          <div class="teams-section">
            <h3>Teams</h3>
            <%= if length(@teams) == 0 do %>
              <div class="no-teams">
                <p>No teams have been created yet. Wait for the admin to create teams!</p>
              </div>
            <% else %>
              <div class="teams-list">
                <%= for team <- @teams do %>
                  <div class={team_box_class(@game, @player, @winner, team)}>
                    <!-- Points Badge -->
                    <div class="team-points-badge" role="img" aria-label={points_label(team.points)}>
                      <%= team.points %>
                    </div>
                    
                    <div class="team-header">
                      <h4><%= team.name %></h4>
                      <%= if is_player_in_team?(@player, team) do %>
                        <span class="team-current-badge">Your team</span>
                      <% end %>
                    </div>
                    <div class="team-members">
                      <%= if length(team.players) == 0 do %>
                        <p class="no-members">No members yet</p>
                      <% else %>
                        <%= for player <- team.players do %>
                          <span class="team-member"><%= player.name %></span>
                        <% end %>
                      <% end %>
                    </div>
                    <%= if @game.state == "locked" and not is_player_in_team?(@player, team) do %>
                      <button 
                        type="button"
                        class="btn btn-primary btn-small team-join-btn"
                        phx-click="join_team"
                        phx-value-team_id={team.id}
                        aria-label={"Join team #{team.name}"}
                      >Join team</button>
                    <% end %>
                  </div>
                <% end %>
              </div>
              <%= if player_in_any_team?(@player, @teams) and @game.state == "locked" do %>
                <div class="team-actions">
                  <button type="button" phx-click="leave_team" class="btn btn-secondary">
                    Leave Current Team
                  </button>
                </div>
              <% end %>
            <% end %>
          </div>
        <% else %>
          <div class="glass-card">
            <h3>Join the game</h3>
            <p>Enter your name to join the game:</p>
            <form id="join-form" phx-submit="join_game" phx-hook="PlayerName">
              <div class="form-group">
                <label for="player_name">Your Name:</label>
                <input 
                  type="text" 
                  id="player_name" 
                  name="player_name" 
                  value={@player_name}
                  required 
                  maxlength="50"
                  autocomplete="nickname"
                  class="form-control"
                  placeholder="Enter your name"
                />
              </div>
              <button type="submit" class="btn btn-primary btn-large">Join Game</button>
            </form>
          </div>
        <% end %>
      <% else %>
        <div class="glass-card not-found">
          <%= if @rate_limited do %>
            <h2>Too many attempts</h2>
            <p>
              Too many wrong game codes were tried from your network. Please wait a minute,
              then check the code with your host and try again.
            </p>
          <% else %>
            <h2>Game not found</h2>
            <p>
              We couldn't find a game with code <%= @game_code %>. Check the code with your host -
              games are removed about a day after they are created.
            </p>
          <% end %>
          <a href="/" class="btn btn-primary">Back to home</a>
        </div>
      <% end %>
    </div>
    """
  end
end
