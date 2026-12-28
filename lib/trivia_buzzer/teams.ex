defmodule TriviaBuzzer.Teams do
  @moduledoc """
  The Teams context.
  """

  import Ecto.Query, warn: false
  alias TriviaBuzzer.Repo
  alias TriviaBuzzer.Players.Player
  alias TriviaBuzzer.Teams.{Team, TeamMembership}

  @doc """
  Returns the list of teams for a game, oldest first, with their players.
  """
  def list_teams_for_game(game_id) do
    from(t in Team,
      where: t.game_id == ^game_id,
      order_by: [asc: t.inserted_at, asc: t.id],
      preload: [:players]
    )
    |> Repo.all()
    |> Enum.map(fn team -> %{team | players: Enum.sort_by(team.players, & &1.id)} end)
  end

  @doc """
  Gets a single team.
  """
  def get_team!(id), do: Repo.get!(Team, id)

  @doc """
  Gets a single team by ID, returns nil if not found.
  """
  def get_team(id) when is_integer(id), do: Repo.get(Team, id)

  def get_team(id) when is_binary(id) do
    case Integer.parse(id) do
      {int_id, ""} -> get_team(int_id)
      _ -> nil
    end
  end

  @doc """
  Creates a team.
  """
  def create_team(attrs \\ %{}) do
    %Team{}
    |> Team.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates a team.
  """
  def update_team(%Team{} = team, attrs) do
    team
    |> Team.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Deletes a team.
  """
  def delete_team(%Team{} = team) do
    Repo.delete(team, stale_error_field: :id)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking team changes.
  """
  def change_team(%Team{} = team, attrs \\ %{}) do
    Team.changeset(team, attrs)
  end

  @doc """
  Gets a player's team membership.
  """
  def get_player_team_membership(player_id) do
    from(tm in TeamMembership,
      where: tm.player_id == ^player_id,
      preload: [:team]
    )
    |> Repo.one()
  end

  @doc """
  Creates a team membership (player joins a team).
  """
  def create_team_membership(attrs \\ %{}) do
    %TeamMembership{}
    |> TeamMembership.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Deletes a team membership (player leaves a team).
  """
  def delete_team_membership(%TeamMembership{} = team_membership) do
    Repo.delete(team_membership)
  end

  @doc """
  Makes a player join a team. If the player is already in a team, they leave that team first.

  Both the player and the team must belong to the given game. The move happens in a
  single transaction, so on `{:error, reason}` the player keeps their current team.
  """
  def join_team(game_id, player_id, team_id) do
    Repo.transaction(fn ->
      # Deleting first takes SQLite's write lock, so the checks below cannot go
      # stale before the insert. A rollback restores the old membership.
      from(tm in TeamMembership, where: tm.player_id == ^player_id) |> Repo.delete_all()

      with {:team, true} <- {:team, in_game?(Team, team_id, game_id)},
           {:player, true} <- {:player, in_game?(Player, player_id, game_id)},
           {:ok, membership} <-
             create_team_membership(%{player_id: player_id, team_id: team_id}) do
        membership
      else
        {:team, false} -> Repo.rollback(:team_not_found)
        {:player, false} -> Repo.rollback(:player_not_found)
        {:error, changeset} -> Repo.rollback(changeset)
      end
    end)
  end

  defp in_game?(schema, id, game_id) do
    from(r in schema, where: r.id == ^id and r.game_id == ^game_id) |> Repo.exists?()
  end

  @doc """
  Makes a player leave their current team.
  """
  def leave_team(player_id) do
    case get_player_team_membership(player_id) do
      nil -> {:ok, nil}
      membership -> delete_team_membership(membership)
    end
  end

  @doc """
  Gets all players in a team.
  """
  def get_team_players(team_id) do
    from(p in Player,
      join: tm in TeamMembership,
      on: tm.player_id == p.id,
      where: tm.team_id == ^team_id
    )
    |> Repo.all()
  end

  @doc """
  Adds points to a team.

  The change is applied in the database, so two host tabs adding points at the
  same time both count.
  """
  def add_points(%Team{} = team, points) when is_integer(points) and points > 0 do
    change_points(team, dynamic([t], t.points + ^points))
  end

  @doc """
  Subtracts points from a team (minimum 0).
  """
  def subtract_points(%Team{} = team, points) when is_integer(points) and points > 0 do
    change_points(team, dynamic([t], fragment("MAX(0, ? - ?)", t.points, ^points)))
  end

  defp change_points(%Team{id: id} = team, new_points) do
    now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)

    query =
      from(t in Team, where: t.id == ^id, update: [set: [points: ^new_points, updated_at: ^now]])

    case Repo.update_all(query, []) do
      {1, _} ->
        {:ok, %{team | points: Repo.one!(from(t in Team, where: t.id == ^id, select: t.points))}}

      {0, _} ->
        {:error, :not_found}
    end
  end

  @doc """
  Counts the teams of a game.
  """
  def count_teams_for_game(game_id) do
    Repo.aggregate(from(t in Team, where: t.game_id == ^game_id), :count, :id)
  end

  @doc """
  Sets the points for a team.
  """
  def set_points(%Team{} = team, points) when is_integer(points) and points >= 0 do
    update_team(team, %{points: points})
  end
end
