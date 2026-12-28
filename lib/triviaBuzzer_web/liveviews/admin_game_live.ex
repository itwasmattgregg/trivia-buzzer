defmodule TriviaBuzzerWeb.AdminGameLive do
  use TriviaBuzzerWeb, :live_view

  alias TriviaBuzzer.{Games, Players, Teams}
  alias Phoenix.PubSub

  # The point changes the UI offers.
  @point_steps [1, 5]

  # A cap on how many teams one game can hold.
  @max_teams 50

  # SQLite's largest integer; anything above it cannot be a real id.
  @max_id 9_223_372_036_854_775_807

  @impl true
  def mount(%{"admin_token" => admin_token}, _session, socket) do
    socket = assign(socket, game: nil, players: [], teams: [], share_url: nil)

    case Games.get_game_by_admin_token(admin_token) do
      nil ->
        {:ok, put_flash(socket, :error, "Game not found")}

      game ->
        # Subscribe before loading the rest, so no change slips in between.
        if connected?(socket), do: PubSub.subscribe(TriviaBuzzer.PubSub, "game:#{game.id}")
        players = Players.list_players_for_game(game.id)
        teams = Teams.list_teams_for_game(game.id)
        game = Games.get_game(game.id) || game
        {:ok, assign(socket, game: game, players: players, teams: teams)}
    end
  end

  @impl true
  def handle_params(_params, _uri, %{assigns: %{game: nil}} = socket), do: {:noreply, socket}

  # The share link uses whatever address the host is visiting.
  def handle_params(_params, uri, socket) do
    %URI{scheme: scheme, host: host, port: port} = URI.parse(uri)
    path = "/game/#{socket.assigns.game.game_code}"
    share_url = URI.to_string(%URI{scheme: scheme, host: host, port: port, path: path})
    {:noreply, assign(socket, share_url: share_url)}
  end

  # Without a game there is nothing to manage.
  @impl true
  def handle_event(_event, _params, %{assigns: %{game: nil}} = socket) do
    {:noreply, put_flash(socket, :error, "Game not found")}
  end

  @impl true
  def handle_event("open_buzzers", _params, socket) do
    case Games.open_buzzers(socket.assigns.game) do
      {:ok, updated_game} ->
        broadcast(socket, {:game_state_changed, "open"})
        {:noreply, assign(socket, game: updated_game)}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Failed to open buzzers")}
    end
  end

  @impl true
  def handle_event("close_buzzers", _params, socket) do
    case Games.close_buzzers(socket.assigns.game) do
      {:ok, %{state: "locked"} = updated_game} ->
        broadcast(socket, {:game_state_changed, "locked"})
        {:noreply, assign(socket, game: updated_game)}

      # Someone buzzed just before the click: the buzz stands.
      {:ok, updated_game} ->
        {:noreply, assign(socket, game: updated_game)}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Failed to close buzzers")}
    end
  end

  @impl true
  def handle_event("reset_game", _params, socket) do
    case Games.reset_game(socket.assigns.game) do
      {:ok, updated_game} ->
        broadcast(socket, {:game_state_changed, "locked"})
        {:noreply, assign(socket, game: updated_game)}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Failed to reset game")}
    end
  end

  @impl true
  def handle_event("copy_code", _params, socket) do
    # Toast message is handled by JavaScript
    {:noreply, socket}
  end

  @impl true
  def handle_event("copy_link", _params, socket) do
    # Toast message is handled by JavaScript
    {:noreply, socket}
  end

  @impl true
  def handle_event("delete_player", %{"player_id" => player_id}, socket) do
    with {:ok, player_id} <- parse_id(player_id),
         {:ok, _player} <- Players.delete_player_in_game(socket.assigns.game.id, player_id) do
      broadcast(socket, {:player_removed, player_id})
      {:noreply, remove_player(socket, player_id)}
    else
      _ -> {:noreply, put_flash(socket, :error, "Failed to remove player")}
    end
  end

  @impl true
  def handle_event("create_team", %{"team_name" => team_name}, socket) do
    game_id = socket.assigns.game.id

    result =
      if Teams.count_teams_for_game(game_id) >= @max_teams,
        do: {:error, :too_many_teams},
        else: Teams.create_team(%{name: team_name, game_id: game_id})

    case result do
      {:error, :too_many_teams} ->
        {:noreply, put_flash(socket, :error, "A game can have at most #{@max_teams} teams")}

      {:ok, team} ->
        broadcast(socket, {:team_created, team})
        {:noreply, reload_teams(socket)}

      {:error, changeset} ->
        {:noreply, put_flash(socket, :error, create_team_error(changeset))}
    end
  end

  @impl true
  def handle_event("delete_team", %{"team_id" => team_id}, socket) do
    case find_team(socket, team_id) do
      nil ->
        {:noreply, put_flash(socket, :error, "Team not found")}

      team ->
        case Teams.delete_team(team) do
          {:ok, _team} ->
            broadcast(socket, {:team_deleted, team.id})
            {:noreply, reload_teams(socket)}

          {:error, _changeset} ->
            {:noreply, put_flash(socket, :error, "Failed to delete team")}
        end
    end
  end

  @impl true
  def handle_event("add_points", %{"team_id" => team_id, "points" => points}, socket) do
    change_points(socket, team_id, points, &Teams.add_points/2, "Failed to add points")
  end

  @impl true
  def handle_event("subtract_points", %{"team_id" => team_id, "points" => points}, socket) do
    change_points(socket, team_id, points, &Teams.subtract_points/2, "Failed to subtract points")
  end

  # Unknown events and malformed payloads must not crash the host's view.
  @impl true
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info({:player_joined, player}, socket) do
    players = Enum.reject(socket.assigns.players, &(&1.id == player.id)) ++ [player]
    {:noreply, assign(socket, players: players)}
  end

  @impl true
  def handle_info({:player_removed, player_id}, socket) do
    {:noreply, remove_player(socket, player_id)}
  end

  # The winner is already saved by the time this message is sent.
  @impl true
  def handle_info({:buzzer_clicked, player}, socket) do
    updated_game = %{socket.assigns.game | state: "buzzed", winner_id: player.id}
    {:noreply, assign(socket, game: updated_game)}
  end

  @impl true
  def handle_info({:game_state_changed, state}, socket) do
    game = socket.assigns.game
    winner_id = if state == "buzzed", do: game.winner_id
    {:noreply, assign(socket, game: %{game | state: state, winner_id: winner_id})}
  end

  @impl true
  def handle_info({:team_created, _team}, socket), do: {:noreply, reload_teams(socket)}

  @impl true
  def handle_info({:team_deleted, _team_id}, socket), do: {:noreply, reload_teams(socket)}

  @impl true
  def handle_info({:team_updated}, socket), do: {:noreply, reload_teams(socket)}

  @impl true
  def handle_info({:team_points_updated, updated_team}, socket) do
    {:noreply, update_team_points(socket, updated_team)}
  end

  @impl true
  def handle_info(_message, socket), do: {:noreply, socket}

  defp broadcast(socket, message) do
    PubSub.broadcast(TriviaBuzzer.PubSub, "game:#{socket.assigns.game.id}", message)
  end

  defp reload_teams(socket) do
    assign(socket, teams: Teams.list_teams_for_game(socket.assigns.game.id))
  end

  defp remove_player(socket, player_id) do
    socket
    |> assign(players: Enum.reject(socket.assigns.players, &(&1.id == player_id)))
    |> reload_teams()
  end

  defp change_points(socket, team_id, points, update_fun, error_message) do
    points = parse_points(points)
    team = find_team(socket, team_id)

    cond do
      is_nil(team) ->
        {:noreply, put_flash(socket, :error, "Team not found")}

      is_nil(points) ->
        {:noreply, put_flash(socket, :error, error_message)}

      true ->
        case update_fun.(team, points) do
          {:ok, updated_team} ->
            broadcast(socket, {:team_points_updated, updated_team})
            {:noreply, update_team_points(socket, updated_team)}

          {:error, _changeset} ->
            {:noreply, put_flash(socket, :error, error_message)}
        end
    end
  end

  # Only the points are taken over: the sender's member list may be out of date.
  defp update_team_points(socket, updated_team) do
    updated_teams =
      Enum.map(socket.assigns.teams, fn team ->
        if team.id == updated_team.id, do: %{team | points: updated_team.points}, else: team
      end)

    assign(socket, teams: updated_teams)
  end

  # Only looks at this game's teams, so other games' teams are out of reach.
  defp find_team(socket, team_id) do
    case parse_id(team_id) do
      {:ok, id} -> Enum.find(socket.assigns.teams, &(&1.id == id))
      :error -> nil
    end
  end

  defp parse_id(value) when is_binary(value) do
    case Integer.parse(value) do
      {id, ""} when id in 1..@max_id -> {:ok, id}
      _ -> :error
    end
  end

  defp parse_id(_value), do: :error

  defp parse_points(value) do
    case parse_id(value) do
      {:ok, points} when points in @point_steps -> points
      _ -> nil
    end
  end

  defp create_team_error(changeset) do
    case changeset.errors[:name] do
      {_message, opts} ->
        cond do
          opts[:constraint] == :unique -> "A team with this name already exists"
          opts[:validation] == :required -> "Please enter a team name"
          opts[:validation] == :length -> "Team names can be at most 50 characters long"
          true -> "Failed to create team"
        end

      nil ->
        "Failed to create team"
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="container">
      <div class="admin-header">
        <h1>Game control center</h1>
        <p>Manage your trivia game in real-time</p>
      </div>
      
      <%= if @game do %>
        <div class="game-info">
          <h2>Game: <%= @game.name %></h2>
          <div class="game-details">
            <div class="detail-item">
              <strong>Game Code:</strong> 
              <span class="game-code"><%= @game.game_code %></span>
              <button 
                type="button"
                phx-click="copy_code" 
                class="btn btn-small btn-secondary"
                data-code={@game.game_code}
                aria-label="Copy game code"
              >
                Copy
              </button>
            </div>
            <div class="detail-item host-key">
              <strong>Host link:</strong>
              <span class="host-key-note">
                This page's address is your key to the game. Bookmark it and keep it to yourself;
                players only need the code or the link at the bottom of this page.
              </span>
            </div>
          </div>
          <div class="game-details" role="status" aria-live="polite">
            <div class="detail-item">
              <strong>Status:</strong> 
              <span class={"status-badge status-#{@game.state}"}>
                <%= String.capitalize(@game.state) %>
              </span>
            </div>
            <%= if @game.winner_id do %>
              <div class="detail-item">
                <strong>Winner:</strong> 
                <span class="winner-name"><%= get_winner_name(@game.winner_id, @players) %></span>
                <%= if winner_team = get_winner_team(@game.winner_id, @teams) do %>
                  <span class="winner-team">(<%= winner_team.name %>)</span>
                <% end %>
              </div>
            <% end %>
          </div>
        </div>

        <div class="game-controls">
          <%= if @game.state == "locked" do %>
            <button type="button" phx-click="open_buzzers" class="btn btn-primary btn-large">
              Open Buzzers
            </button>
            <p class="control-hint">Click to allow players to buzz in</p>
          <% end %>
          <%= if @game.state == "open" do %>
            <button type="button" phx-click="close_buzzers" class="btn btn-secondary btn-large">
              Close Buzzers
            </button>
            <p class="control-hint">Buzzers are open! Waiting for players to buzz...</p>
          <% end %>
          <%= if @game.state == "buzzed" do %>
            <button type="button" phx-click="reset_game" class="btn btn-secondary btn-large">
              Reset Game
            </button>
            <p class="control-hint">Click to start the next question</p>
          <% end %>
        </div>

        <div class="players-list">
          <h3>Players (<%= length(@players) %>)</h3>
          <%= if length(@players) == 0 do %>
            <div class="no-players">
              <p>No players have joined yet. Share the game code to get started!</p>
            </div>
          <% else %>
            <%= for player <- @players do %>
              <div class="player-item">
                <span class="player-name"><%= player.name %></span>
                <%= if @game.winner_id == player.id do %>
                  <span class="winner-badge">Winner!</span>
                <% end %>
                <button 
                  type="button"
                  phx-click="delete_player" 
                  phx-value-player_id={player.id}
                  class="btn btn-small btn-danger"
                  title="Remove player"
                  aria-label={"Remove player #{player.name}"}
                  data-confirm={"Remove #{player.name} from the game?"}
                >
                  ×
                </button>
              </div>
            <% end %>
          <% end %>
        </div>

        <div class="teams-section">
          <h3>Teams (<%= length(@teams) %>)</h3>
          <div class="team-management">
            <form phx-submit="create_team" class="team-form">
              <div class="form-group">
                <label for="team_name" class="sr-only">Team name</label>
                <input 
                  type="text" 
                  id="team_name"
                  name="team_name" 
                  maxlength="50"
                  placeholder="Enter team name" 
                  required 
                  class="form-control"
                />
                <button type="submit" class="btn btn-primary">Add Team</button>
              </div>
            </form>
          </div>
          
          <%= if length(@teams) == 0 do %>
            <div class="no-teams">
              <p>No teams created yet. Create teams to organize players!</p>
            </div>
          <% else %>
            <div class="teams-list">
              <%= for team <- @teams do %>
                <div class={"team-item #{if team_buzzed_first?(@game, team), do: "team-winner", else: ""}"}>
                  <div class="team-header">
                    <h4><%= team.name %></h4>
                    <%= if team_buzzed_first?(@game, team) do %>
                      <span class="team-winner-badge">Winner Team!</span>
                    <% end %>
                    <button 
                      type="button"
                      phx-click="delete_team" 
                      phx-value-team_id={team.id}
                      class="btn btn-small btn-danger"
                      title="Delete team"
                      aria-label={"Delete team #{team.name}"}
                      data-confirm={"Delete team #{team.name}? Its points will be lost."}
                    >
                      ×
                    </button>
                  </div>
                  
                  <!-- Points Management -->
                  <div class="team-points">
                    <div class="points-display">
                      <span class="points-label">Points:</span>
                      <span class="points-value"><%= team.points %></span>
                    </div>
                    <div class="points-controls">
                      <button 
                        type="button"
                        phx-click="subtract_points" 
                        phx-value-team_id={team.id}
                        phx-value-points="5"
                        class="btn btn-small btn-warning"
                        title="Subtract 5 points"
                        aria-label={"Subtract 5 points from #{team.name}"}
                      >
                        -5
                      </button>
                      <button 
                        type="button"
                        phx-click="subtract_points" 
                        phx-value-team_id={team.id}
                        phx-value-points="1"
                        class="btn btn-small btn-warning"
                        title="Subtract 1 point"
                        aria-label={"Subtract 1 point from #{team.name}"}
                      >
                        -1
                      </button>
                      <button 
                        type="button"
                        phx-click="add_points" 
                        phx-value-team_id={team.id}
                        phx-value-points="1"
                        class="btn btn-small btn-success"
                        title="Add 1 point"
                        aria-label={"Add 1 point to #{team.name}"}
                      >
                        +1
                      </button>
                      <button 
                        type="button"
                        phx-click="add_points" 
                        phx-value-team_id={team.id}
                        phx-value-points="5"
                        class="btn btn-small btn-success"
                        title="Add 5 points"
                        aria-label={"Add 5 points to #{team.name}"}
                      >
                        +5
                      </button>
                    </div>
                  </div>
                  <div class="team-members">
                    <%= if length(team.players) == 0 do %>
                      <p class="no-members">No members yet</p>
                    <% else %>
                      <%= for player <- team.players do %>
                        <span class={"team-member #{if @game.winner_id == player.id, do: "winner-player", else: ""}"}><%= player.name %></span>
                      <% end %>
                    <% end %>
                  </div>
                </div>
              <% end %>
            </div>
          <% end %>
        </div>

        <div class="share-section">
          <h3>Share your game</h3>
          <p>Send this link to your players:</p>
          <div class="share-link">
            <input 
              type="text" 
              value={@share_url}
              readonly 
              aria-label="Link for players to join the game"
              class="form-control"
            />
            <button 
              type="button"
              phx-click="copy_link" 
              class="btn btn-small btn-primary"
              data-link={@share_url}
            >
              Copy Link
            </button>
          </div>
        </div>
      <% else %>
        <div class="error">
          <p>Game not found. Please check the URL.</p>
        </div>
      <% end %>
    </div>
    """
  end

  defp get_winner_name(winner_id, players) do
    case Enum.find(players, &(&1.id == winner_id)) do
      nil -> "Unknown"
      player -> player.name
    end
  end

  defp team_buzzed_first?(game, team) do
    if game.winner_id do
      Enum.any?(team.players, &(&1.id == game.winner_id))
    else
      false
    end
  end

  defp get_winner_team(winner_id, teams) do
    Enum.find(teams, fn team ->
      Enum.any?(team.players, &(&1.id == winner_id))
    end)
  end
end
