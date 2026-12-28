defmodule TriviaBuzzer.Players do
  @moduledoc """
  The Players context.
  """

  import Ecto.Query, warn: false
  alias TriviaBuzzer.Repo
  alias TriviaBuzzer.Players.Player

  @doc """
  Returns the list of players for a game, in the order they joined.
  """
  def list_players_for_game(game_id) do
    from(p in Player,
      where: p.game_id == ^game_id,
      order_by: [asc: p.inserted_at, asc: p.id]
    )
    |> Repo.all()
  end

  @doc """
  Counts the players of a game.
  """
  def count_players_for_game(game_id) do
    Repo.aggregate(from(p in Player, where: p.game_id == ^game_id), :count, :id)
  end

  @doc """
  Gets a single player.
  """
  def get_player!(id), do: Repo.get!(Player, id)

  @doc """
  Gets a single player by ID, returns nil if not found.
  """
  def get_player(id) when is_integer(id), do: Repo.get(Player, id)

  def get_player(id) when is_binary(id) do
    case Integer.parse(id) do
      {int_id, ""} -> get_player(int_id)
      _ -> nil
    end
  end

  @doc """
  Gets a player by ID, but only if they belong to the given game.
  """
  def get_player_in_game(game_id, player_id) do
    Repo.get_by(Player, id: player_id, game_id: game_id)
  end

  @doc """
  Creates a player.
  """
  def create_player(attrs \\ %{}) do
    %Player{}
    |> Player.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates a player.
  """
  def update_player(%Player{} = player, attrs) do
    player
    |> Player.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Deletes a player.
  """
  def delete_player(%Player{} = player) do
    Repo.delete(player, stale_error_field: :id)
  end

  def delete_player(id) when is_integer(id) do
    case Repo.get(Player, id) do
      nil -> {:error, :not_found}
      player -> delete_player(player)
    end
  end

  @doc """
  Deletes a player, but only if they belong to the given game.
  """
  def delete_player_in_game(game_id, player_id) do
    case get_player_in_game(game_id, player_id) do
      nil -> {:error, :not_found}
      player -> delete_player(player)
    end
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking player changes.
  """
  def change_player(%Player{} = player, attrs \\ %{}) do
    Player.changeset(player, attrs)
  end
end
