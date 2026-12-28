defmodule TriviaBuzzer.Games.Cleanup do
  @moduledoc """
  Handles cleanup of old games and related data.
  """

  import Ecto.Query, warn: false
  alias TriviaBuzzer.Repo
  alias TriviaBuzzer.Games.Game

  @max_age_seconds 24 * 60 * 60

  @doc """
  Deletes games that were created more than 24 hours ago and returns how many were deleted.

  Their players, teams and team memberships go with them through the `ON DELETE CASCADE`
  foreign keys. It is a single SQL statement, so it is atomic: either everything is
  deleted or nothing is.
  """
  def cleanup_old_games do
    {count, _} = Repo.delete_all(old_games_query())
    count
  end

  @doc """
  Gets statistics about games in the database.
  """
  def game_stats do
    total_games = Repo.aggregate(Game, :count, :id)
    old_games = Repo.aggregate(old_games_query(), :count, :id)

    %{
      total_games: total_games,
      old_games: old_games,
      recent_games: total_games - old_games
    }
  end

  defp old_games_query do
    cutoff = NaiveDateTime.add(NaiveDateTime.utc_now(), -@max_age_seconds)

    from(g in Game, where: g.inserted_at < ^cutoff)
  end
end
