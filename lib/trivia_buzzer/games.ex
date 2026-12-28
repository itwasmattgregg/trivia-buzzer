defmodule TriviaBuzzer.Games do
  @moduledoc """
  The Games context.
  """

  import Ecto.Query, warn: false
  alias TriviaBuzzer.Repo
  alias TriviaBuzzer.Games.Game
  alias TriviaBuzzer.Players.Player

  @code_attempts 5

  @doc """
  Returns the list of games.
  """
  def list_games do
    Repo.all(Game)
  end

  @doc """
  Gets a single game.
  """
  def get_game!(id), do: Repo.get!(Game, id)

  @doc """
  Gets a single game, returns nil if not found.
  """
  def get_game(id), do: Repo.get(Game, id)

  @doc """
  Gets a game by game code. Case and surrounding whitespace are ignored.
  """
  def get_game_by_code(game_code) do
    Repo.get_by(Game, game_code: normalize_game_code(game_code))
  end

  @doc """
  Normalizes a game code typed by a person: codes are stored in lowercase.
  """
  def normalize_game_code(game_code) when is_binary(game_code) do
    game_code |> String.trim() |> String.downcase()
  end

  def normalize_game_code(_game_code), do: ""

  @doc """
  Gets a game by admin token.
  """
  def get_game_by_admin_token(admin_token) do
    Repo.get_by(Game, admin_token: admin_token)
  end

  @doc """
  Creates a game.
  """
  def create_game(attrs \\ %{}) do
    %Game{}
    |> Game.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Creates a game with a generated game code and admin token.

  Game codes are short, so a new one can collide with an existing game. In that
  case new ones are generated, up to #{@code_attempts} attempts in total.
  """
  def create_game_with_codes(name, code_generator \\ &generate_game_code/0) do
    create_game_with_codes(name, code_generator, @code_attempts)
  end

  defp create_game_with_codes(name, code_generator, attempts_left) do
    attrs = %{name: name, game_code: code_generator.(), admin_token: generate_admin_token()}

    with {:error, changeset} <- create_game(attrs) do
      if attempts_left > 1 and code_taken?(changeset) do
        create_game_with_codes(name, code_generator, attempts_left - 1)
      else
        {:error, changeset}
      end
    end
  end

  defp code_taken?(changeset) do
    Enum.any?(changeset.errors, fn {field, {_message, opts}} ->
      field in [:game_code, :admin_token] and opts[:constraint] == :unique
    end)
  end

  defp generate_game_code do
    :crypto.strong_rand_bytes(3) |> Base.encode32(case: :lower, padding: false)
  end

  defp generate_admin_token do
    :crypto.strong_rand_bytes(16) |> Base.url_encode64(padding: false)
  end

  @doc """
  Updates a game.
  """
  def update_game(%Game{} = game, attrs) do
    game
    |> Game.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Deletes a game.
  """
  def delete_game(%Game{} = game) do
    Repo.delete(game)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking game changes.
  """
  def change_game(%Game{} = game, attrs \\ %{}) do
    Game.changeset(game, attrs)
  end

  @doc """
  Opens the buzzers and clears any previous winner.
  """
  def open_buzzers(%Game{} = game), do: set_state(game, "open")

  @doc """
  Closes the buzzers without anyone having buzzed.

  Only an open game is closed. If a player buzzed a moment before the host
  clicked, the buzz stands and the current (buzzed) game is returned instead.
  """
  def close_buzzers(%Game{id: id} = game) do
    query = from(g in Game, where: g.id == ^id and g.state == "open")

    case Repo.update_all(query, set: [state: "locked", winner_id: nil, updated_at: now()]) do
      {1, _} ->
        {:ok, %{game | state: "locked", winner_id: nil}}

      {0, _} ->
        case get_game(id) do
          nil -> {:error, :not_found}
          current -> {:ok, current}
        end
    end
  end

  @doc """
  Resets the game state for the next question.
  """
  def reset_game(%Game{} = game), do: set_state(game, "locked")

  # Writes directly instead of through a changeset: the caller's struct may be
  # stale, and a changeset would skip fields that look unchanged.
  defp set_state(%Game{id: id} = game, state) do
    query = from(g in Game, where: g.id == ^id)

    case Repo.update_all(query, set: [state: state, winner_id: nil, updated_at: now()]) do
      {1, _} -> {:ok, %{game | state: state, winner_id: nil}}
      {0, _} -> {:error, :not_found}
    end
  end

  @doc """
  Records a buzz. The first player to buzz while the game is open wins.

  This is a single conditional update, so when several players buzz at the same
  time exactly one of them gets `:ok`. Everyone else gets `{:error, :not_open}`,
  as does a player who is not (or no longer) in the game.
  """
  def buzz(game_id, player_id) do
    player_in_game = from(p in Player, where: p.id == ^player_id and p.game_id == ^game_id)

    query =
      from(g in Game,
        where: g.id == ^game_id and g.state == "open",
        where: exists(player_in_game)
      )

    case Repo.update_all(query, set: [state: "buzzed", winner_id: player_id, updated_at: now()]) do
      {1, _} -> :ok
      {0, _} -> {:error, :not_open}
    end
  end

  defp now, do: NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)
end
