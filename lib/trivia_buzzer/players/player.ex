defmodule TriviaBuzzer.Players.Player do
  use Ecto.Schema
  import Ecto.Changeset

  schema "players" do
    field :name, :string

    belongs_to :game, TriviaBuzzer.Games.Game

    timestamps()
  end

  @doc false
  def changeset(player, attrs) do
    player
    |> cast(attrs, [:name, :game_id])
    |> trim_name()
    |> validate_required([:name, :game_id])
    |> validate_length(:name, max: 50, count: :codepoints)
  end

  # Only touches a name that is actually being changed.
  defp trim_name(changeset) do
    case fetch_change(changeset, :name) do
      {:ok, name} when is_binary(name) -> put_change(changeset, :name, String.trim(name))
      _ -> changeset
    end
  end
end
