defmodule TriviaBuzzer.Games.Game do
  use Ecto.Schema
  import Ecto.Changeset

  schema "games" do
    field :name, :string
    field :game_code, :string
    field :admin_token, :string
    field :state, :string, default: "locked"

    has_many :players, TriviaBuzzer.Players.Player
    has_many :teams, TriviaBuzzer.Teams.Team
    belongs_to :winner, TriviaBuzzer.Players.Player, foreign_key: :winner_id

    timestamps()
  end

  @doc false
  def changeset(game, attrs) do
    game
    |> cast(attrs, [:name, :game_code, :admin_token, :state, :winner_id])
    |> trim_name()
    |> validate_required([:name, :game_code, :admin_token])
    |> validate_length(:name, max: 100, count: :codepoints)
    |> validate_inclusion(:state, ["locked", "open", "buzzed"])
    |> unique_constraint(:game_code)
    |> unique_constraint(:admin_token)
  end

  # Only touches a name that is actually being changed.
  defp trim_name(changeset) do
    case fetch_change(changeset, :name) do
      {:ok, name} when is_binary(name) -> put_change(changeset, :name, String.trim(name))
      _ -> changeset
    end
  end
end
