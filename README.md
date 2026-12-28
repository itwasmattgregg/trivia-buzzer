# Trivia Buzzer

A Phoenix LiveView application for running online trivia games with real-time buzzers and team management.

## Features

- **Admin Interface**: Create games, manage players, control buzzer states, and organize teams
- **Player Interface**: Join games with a simple code, buzz in when ready, join teams
- **Team Management**: Create teams, assign players, track team performance
- **Real-time Updates**: Live synchronization between admin and players
- **Game States**: Locked → Open → Buzzed → Reset cycle
- **Smart Team Switching**: Players can only switch teams when buzzers are locked
- **Winner Highlighting**: Visual indicators for winning teams and players
- **No Authentication**: Simple, fast setup for trivia games

## Quick Start

1. **Install Elixir and SQLite** (see SETUP.md for detailed instructions).
2. **Setup the app** (deps, SQLite DB, migrations, seeds):
   ```bash
   mix deps.get
   mix ecto.setup
   mix phx.server
   ```
3. **Visit `http://localhost:4000`** to start creating games!

The app uses SQLite. `mix ecto.setup` creates the database, runs migrations, and loads seeds—no separate database server required.

## How It Works

1. **Admin creates a game** → Gets a unique game code
2. **Players join** using the game code at `/game/[CODE]`
3. **Admin creates teams** → Organize players into teams with custom names
4. **Players join teams** → Click team boxes to join (only when buzzers are locked)
5. **Admin opens buzzers** → Players can buzz in
6. **First buzzer wins** → Winning team and player are highlighted
7. **Admin resets** → Ready for next question, teams remain organized

## Game States

- **Locked**: Default state, buzzers disabled, team switching allowed
- **Open**: Players can buzz in, team switching disabled
- **Buzzed**: Someone buzzed, all locked, winning team highlighted

## Team Management

### For Admins:
- **Create Teams**: Add teams with custom names
- **Delete Teams**: Remove teams (players are automatically removed)
- **View Team Performance**: See which team buzzed first
- **Team Highlighting**: Winning teams get special visual treatment

### For Players:
- **Join Teams**: Click team boxes to join (only when buzzers are locked)
- **Leave Teams**: Switch between teams or leave entirely
- **Team Restrictions**: Cannot switch teams during active gameplay
- **Visual Feedback**: Clear indicators for team membership and availability

## Data Retention

Games, along with all their players and teams, are deleted automatically about 24 hours after they are created.

## Development

Requires Elixir 1.15 or later (the Docker image and CI use 1.17 on Erlang/OTP 27).

```bash
mix test                      # run the test suite
mix format                    # format the code
mix format --check-formatted  # what CI checks
mix hex.audit                 # look for retired packages
```

Every push and pull request runs these checks and a Docker build in GitHub Actions (`.github/workflows/ci.yml`).

Where things live:

- `lib/trivia_buzzer/`: games, players and teams (contexts and schemas), and the cleanup of old games
- `lib/triviaBuzzer/`: application startup, database repo and release tasks
- `lib/triviaBuzzer_web/`: endpoint, router, LiveViews (`liveviews/`), controllers and templates
- `assets/`: JavaScript and CSS
- `priv/repo/migrations/`: database migrations
- `test/`: tests

See DEPLOYMENT.md for deploying to Fly.io.

## Learn more

  * Official website: https://www.phoenixframework.org/
  * Guides: https://hexdocs.pm/phoenix/overview.html
  * Docs: https://hexdocs.pm/phoenix
