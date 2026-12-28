defmodule TriviaBuzzer.Teams.Team do
  use Ecto.Schema
  import Ecto.Changeset

  schema "teams" do
    field :name, :string
    field :points, :integer, default: 0
    belongs_to :game, TriviaBuzzer.Games.Game
    has_many :team_memberships, TriviaBuzzer.Teams.TeamMembership
    has_many :players, through: [:team_memberships, :player]

    timestamps()
  end

  @doc false
  def changeset(team, attrs) do
    team
    |> cast(attrs, [:name, :game_id, :points])
    |> trim_name()
    |> validate_required([:name, :game_id])
    |> validate_length(:name, min: 1, max: 50, count: :codepoints)
    |> validate_number(:points, greater_than_or_equal_to: 0)
    |> unique_constraint(:name, name: :teams_name_game_id_index)
  end

  # Only touches a name that is actually being changed.
  defp trim_name(changeset) do
    case fetch_change(changeset, :name) do
      {:ok, name} when is_binary(name) -> put_change(changeset, :name, String.trim(name))
      _ -> changeset
    end
  end
end
