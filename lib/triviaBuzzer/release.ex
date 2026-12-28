defmodule TriviaBuzzer.Release do
  @moduledoc """
  Used for executing DB release tasks when run in production without Mix
  installed.

  The running app migrates its own database on boot (see
  `TriviaBuzzer.Application`), so these are only needed for manual work, for
  example `bin/migrate` over `fly ssh console`.
  """
  @app :trivia_buzzer

  def migrate do
    load_app()

    for repo <- repos() do
      ensure_database_dir(repo)
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end

    :ok
  end

  def rollback(repo, version) do
    load_app()
    {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :down, to: version))
  end

  defp ensure_database_dir(repo) do
    case Keyword.get(repo.config(), :database) do
      path when is_binary(path) -> File.mkdir_p(Path.dirname(path))
      _ -> :ok
    end
  end

  defp repos do
    Application.fetch_env!(@app, :ecto_repos)
  end

  defp load_app do
    Application.load(@app)
  end
end
