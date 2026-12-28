# Fly.io Deployment Guide

## Overview

This app uses SQLite3 with Fly.io persistent volumes for database storage. This provides a cost-effective solution since games and all their data are automatically deleted about 24 hours after they are created.

## Database Migration: PostgreSQL → SQLite

The app has been migrated from PostgreSQL to SQLite3 for reduced hosting costs:

- **Development**: SQLite database at `priv/dev.db`
- **Test**: SQLite database at `priv/test*.db`
- **Production**: SQLite database at `/data/trivia_buzzer.db` (on Fly.io volume)

## Deployment Steps

### 1. Create Persistent Volume

SQLite requires persistent storage. Create a volume first:

```bash
# Create a 1GB volume for the SQLite database
fly volumes create trivia_buzzer_data --size 1
```

### 2. Set Environment Variables

```bash
# Generate a secret key
mix phx.gen.secret

# Set the secret key (replace with your generated key)
fly secrets set SECRET_KEY_BASE="your_secret_key_here"
```

**Note**: Unlike PostgreSQL deployments, no `DATABASE_URL` is needed since SQLite uses a local file.

### 3. Deploy the Application

```bash
# Deploy to Fly.io
fly deploy

# Check the status
fly status

# View logs
fly logs
```

### 4. Verify Deployment

- Visit your app URL: `https://triviabuzzer.fly.dev`
- Check health endpoint: `https://triviabuzzer.fly.dev/health`
- Test creating a game and joining as a player

## Key Configuration

### Database Configuration (`config/runtime.exs`)

```elixir
if config_env() == :prod do
  # Configure SQLite database path
  # Uses /data directory which will be mounted as a Fly.io volume
  database_path = "/data/trivia_buzzer.db"

  config :trivia_buzzer, TriviaBuzzer.Repo,
    database: database_path,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "1"),
    journal_mode: :delete,
    queue_target: 5_000,
    queue_interval: 1_000,
    timeout: 30_000
end
```

The pool size is deliberately `1`: SQLite locks the whole file for writes, and several connections can cause visibility issues after migrations. `journal_mode: :delete` keeps the database in a single file on the volume instead of using a write-ahead log.

### Migrations

The app migrates its own database every time it boots, before it starts serving requests (`Ecto.Migrator` in `lib/triviaBuzzer/application.ex`, active only inside a release). There is no `release_command` in `fly.toml`: Fly.io runs release commands on a temporary machine that does not have the `/data` volume, so a migration there would never reach the real database.

`/app/bin/migrate` still exists for manual use over `fly ssh console`.

### Fly.io Configuration (`fly.toml`)

```toml
[mounts]
  source = "trivia_buzzer_data"
  destination = "/data"

[env]
  PHX_HOST = "triviabuzzer.fly.dev"
  PORT = "8080"
  PHX_SERVER = "true"
  TRUSTED_PROXY_HOPS = "2"
```

`TRUSTED_PROXY_HOPS` tells the app how many proxies are in front of it, so that rate limits apply to the real visitor address: `2` when Cloudflare sits in front of Fly.io (the current setup for `trivia-buzzer.com`), `1` for Fly.io alone. If it is set too low, all visitors arriving through the same proxy share one limit; if it is set too high, a visitor can dodge the limits by sending a made-up `X-Forwarded-For` header.

### Docker Image (`Dockerfile`)

The image is built with Elixir 1.17.3 on Erlang/OTP 27 (the versions are the `ARG`s at the top of the `Dockerfile`) and runs on a slim Debian image that contains only the release. The entrypoint (`docker-init.sh`) starts as root just long enough to hand the `/data` volume to the unprivileged `nobody` user, then runs the app as that user.

## Rate Limits and Caps

To keep the small SQLite volume from being filled and game codes from being guessed in bulk:

- A visitor can create 20 games per hour.
- A visitor can try 20 wrong game codes per minute (correct codes are never counted, so a whole classroom behind one address can join).
- A game holds at most 200 players and 50 teams.

The two rate limits can be changed in config (`config :trivia_buzzer, TriviaBuzzer.RateLimiter, limits: [...]`). Counters are kept in memory on the single machine and reset when it restarts.

## Cleanup Scheduler

The app includes a cleanup scheduler that runs about one minute after the app starts and then every hour, and deletes games created more than 24 hours ago. A game is therefore removed at most about 25 hours after it was created, as long as the app is running. This ensures the SQLite database stays manageable and keeps hosting costs low:

- Cleanup runs via `TriviaBuzzer.Scheduler.CleanupScheduler`
- Deletes old games and all associated players, teams, and team memberships
- Foreign keys ensure proper cascade deletion
- If a run fails, the error is logged and the next hourly run tries again

## Security Headers

The endpoint (`lib/triviaBuzzer_web/endpoint.ex`) sets these response headers:

- `content-security-policy`: limits scripts, styles, frames and connections to the app itself and the services it uses (Cloudflare Web Analytics, Ko-fi). Inline scripts and styles only run if they carry the per-request nonce from the header; the app itself has none. Add new third-party origins here. It is not set on static files.
- `referrer-policy`: `strict-origin-when-cross-origin`, so the admin token in `/admin/...` URLs is not sent to other sites
- `permissions-policy`: turns off the camera, microphone, geolocation, payment and USB features
- `strict-transport-security`: `max-age=31536000`, only on HTTPS responses

**Note**: Once a browser has received the `strict-transport-security` header, it only uses HTTPS for that host for a year. Keep HTTPS working on every host that serves the app.

The session cookie is marked `Secure` in production (`secure_session_cookie` in `config/prod.exs`), so browsers only send it over HTTPS.

Redirecting HTTP to HTTPS is done by Fly.io (`force_https` in `fly.toml`), not by the app, so that Fly.io's plain HTTP check of `/health` keeps working.

## Troubleshooting

### If the app fails to start:

1. **Check logs**: `fly logs`
2. **Verify volume is attached**: `fly volumes list`
3. **Check environment variables**: `fly secrets list`
4. **Test locally**: Run `MIX_ENV=prod mix phx.server` to test production config. Over plain `http://localhost` the browser will not send the `Secure` session cookie, so LiveView pages cannot connect; set `secure_session_cookie: false` in `config/prod.exs` on your machine for that test, or build and run the Docker image behind HTTPS.

### Common Issues:

- **Database file permissions**: Ensure the `/data` directory is writable
- **Volume not mounted**: Verify volume exists with `fly volumes list`
- **Port binding issues**: Ensure `PHX_SERVER=true` is set
- **Migration failures**: The app stops during boot if a migration fails; check `fly logs` for the SQLite error

### Viewing Database Content

```bash
# SSH into the Fly.io machine
fly ssh console

# Access the SQLite database
sqlite3 /data/trivia_buzzer.db

# Run SQL commands
SELECT * FROM games;
.quit
```

## Monitoring

- **Health endpoint**: `https://triviabuzzer.fly.dev/health` returns 200 when the web server is up and the database answers a query, and 503 when the database cannot be reached
- **Fly.io dashboard**: Monitor machine status and logs
- **Volume usage**: Check volume size with `fly volumes list`
- **Database stats**: After each run, the cleanup scheduler logs how many games it removed and how many remain

## Backup Considerations

Since games are deleted about 24 hours after creation, backups are typically not necessary. However, if you need to backup the SQLite database:

```bash
# SSH into machine and copy database
fly ssh console
cp /data/trivia_buzzer.db /data/backup.db
exit

# Or use fly volumes to create a snapshot
# (if supported by Fly.io)
```

## Advantages of SQLite

- **Zero-cost database**: No managed database service fees
- **Simpler deployment**: No external database connections
- **Perfect fit**: Single-instance writes, automatic cleanup, moderate traffic
- **Persistent storage**: Fly.io volumes provide durability across restarts
- **Easy debugging**: Single-file database is easy to inspect and understand

The app should now deploy successfully with reduced hosting costs! 🚀