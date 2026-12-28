defmodule TriviaBuzzerWeb.HomeLive do
  use TriviaBuzzerWeb, :live_view

  alias TriviaBuzzer.{Games, RateLimiter}
  alias TriviaBuzzerWeb.ClientIP

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       game_code: "",
       game_name: "",
       flash_message: nil,
       client_ip: ClientIP.from_socket(socket)
     ), layout: {TriviaBuzzerWeb.LayoutView, :marketing_live}}
  end

  @impl true
  def handle_event("join_game", %{"game_code" => game_code}, socket) do
    ip = socket.assigns.client_ip

    with :ok <- RateLimiter.check(:game_lookup_miss, ip),
         %{} = game <- Games.get_game_by_code(game_code) do
      {:noreply, redirect(socket, to: "/game/#{game.game_code}")}
    else
      nil ->
        # Only wrong codes count towards the limit.
        RateLimiter.hit(:game_lookup_miss, ip)
        {:noreply, toast(socket, "Game not found. Please check the game code.")}

      {:error, :rate_limited} ->
        {:noreply, toast(socket, "Too many wrong codes. Please wait a minute and try again.")}
    end
  end

  @impl true
  def handle_event("create_game", %{"game_name" => name}, socket) do
    with :ok <- RateLimiter.hit(:create_game, socket.assigns.client_ip),
         {:ok, game} <- Games.create_game_with_codes(name) do
      {:noreply, redirect(socket, to: "/admin/#{game.admin_token}")}
    else
      {:error, :rate_limited} ->
        message = "You have created a lot of games. Please try again in a little while."
        {:noreply, put_flash(socket, :error, message)}

      {:error, changeset} ->
        {:noreply, put_flash(socket, :error, create_game_error(changeset))}
    end
  end

  defp toast(socket, message) do
    push_event(socket, "toast", %{message: message, type: "danger"})
  end

  @impl true
  def render(assigns) do
    ~H"""
    <!-- Structured Data for SEO -->
    <script type="application/ld+json">
    {
      "@context": "https://schema.org",
      "@type": "WebApplication",
      "name": "Trivia Buzzer",
      "description": "Create instant trivia games with real-time buzzers and team management. Perfect for online trivia nights, classroom quizzes, and team building events.",
      "url": "https://trivia-buzzer.com",
      "applicationCategory": "GameApplication",
      "operatingSystem": "Web Browser",
      "offers": {
        "@type": "Offer",
        "price": "0",
        "priceCurrency": "USD"
      },
      "creator": {
        "@type": "Person",
        "name": "Matt Gregg",
        "url": "https://codegregg.com"
      },
      "featureList": [
        "Real-time trivia games",
        "Team management",
        "Live buzzer system",
        "Mobile friendly",
        "No downloads required"
      ]
    }
    </script>

    <main id="main-content" class="mk-main">
      <section class="mk-hero" aria-labelledby="hero-heading">
        <div class="mk-hero__copy">
          <h1 id="hero-heading" class="mk-hero__title">
            <span class="mk-eyebrow">Trivia Buzzer <span aria-hidden="true">/</span> free real-time buzzers</span>
            <span class="mk-hero__line">First</span>
            <span class="mk-hero__line mk-hero__line--buzz">buzz</span>
            <span class="mk-hero__line">wins<span class="mk-hero__dot" aria-hidden="true"></span></span>
          </h1>
          <p class="mk-lead">
            Name a game, share a short code, and every phone in the room becomes a buzzer.
            You open the floor; the first press locks everyone else out.
          </p>
          <p class="mk-audience">For online trivia nights, classroom quizzes and team-building events.</p>
        </div>

        <div class="mk-console" aria-label="Game actions">
          <form phx-submit="create_game" class="mk-slot mk-slot--host create-form">
            <h2 class="mk-slot__title"><span class="mk-slot__key">Host</span> Create a game</h2>
            <label for="game_name" class="mk-label">Game name</label>
            <div class="mk-field">
              <input
                type="text"
                name="game_name"
                id="game_name"
                value={@game_name}
                placeholder="Friday Night Trivia"
                required
                autocomplete="off"
                class="mk-input"
              />
              <button type="submit" class="mk-btn mk-btn--buzz">Create game</button>
            </div>
            <p class="mk-hint">You get a host screen and a code to share. No sign-up.</p>
          </form>

          <form phx-submit="join_game" class="mk-slot mk-slot--join join-form">
            <h2 class="mk-slot__title"><span class="mk-slot__key">Play</span> Join a game</h2>
            <label for="game_code" class="mk-label">Game code</label>
            <div class="mk-field">
              <input
                type="text"
                name="game_code"
                id="game_code"
                value={@game_code}
                placeholder="abc23"
                required
                autocomplete="off"
                autocapitalize="none"
                spellcheck="false"
                class="mk-input mk-input--code"
              />
              <button type="submit" class="mk-btn mk-btn--go">Join game</button>
            </div>
            <p class="mk-hint">Your host has the code.</p>
          </form>
        </div>

        <ol class="mk-cycle" aria-label="A round moves through three states">
          <li class="mk-cycle__step mk-cycle__step--locked"><span class="mk-cycle__lamp" aria-hidden="true"></span>Locked</li>
          <li class="mk-cycle__step mk-cycle__step--open"><span class="mk-cycle__lamp" aria-hidden="true"></span>Open</li>
          <li class="mk-cycle__step mk-cycle__step--buzzed"><span class="mk-cycle__lamp" aria-hidden="true"></span>Buzzed</li>
          <li class="mk-cycle__step mk-cycle__step--reset">Reset, next question</li>
        </ol>
      </section>

      <section id="try" class="mk-demo" aria-labelledby="try-heading">
        <div class="mk-demo__intro">
          <p class="mk-kicker">Try a round</p>
          <h2 id="try-heading" class="mk-h2">Play both sides, right&nbsp;here.</h2>
          <p class="mk-body">
            The left panel is what the host controls. The right one is a player's phone.
            Open the buzzers, then hit the button.
          </p>
          <p class="mk-note">
            A one-visitor demo. It runs over the same kind of live connection a real game uses,
            and nothing is saved.
          </p>
        </div>
        <.live_component module={TriviaBuzzerWeb.BuzzerDemoComponent} id="buzzer-demo" />
      </section>

      <section id="how" class="mk-how" aria-labelledby="how-heading">
        <div class="mk-how__head">
          <p class="mk-kicker">How it works</p>
          <h2 id="how-heading" class="mk-h2">Four steps to the first question.</h2>
        </div>
        <ol class="mk-steps">
          <li class="mk-step">
            <h3>Create a game</h3>
            <p>Type a name. You get a host screen and a unique game code. That is the whole setup.</p>
          </li>
          <li class="mk-step">
            <h3>Share the code</h3>
            <p>Read it out, or send the join link by text, email or chat. Players open it on whatever is in their pocket.</p>
          </li>
          <li class="mk-step">
            <h3>Organize teams</h3>
            <p>Add teams with your own names and let players pick one. Keep score with the +1 and +5 buttons.</p>
          </li>
          <li class="mk-step">
            <h3>Start playing</h3>
            <p>Ask the question, open the buzzers and see who got there first. Reset and go again.</p>
          </li>
        </ol>
      </section>

      <section class="mk-rules" aria-labelledby="rules-heading">
        <div class="mk-rules__head">
          <p class="mk-kicker">Fair play</p>
          <h2 id="rules-heading" class="mk-h2">Three states. No&nbsp;arguing.</h2>
          <p class="mk-body">
            Every game is in exactly one state, and every screen shows the same one.
            That is the entire rulebook.
          </p>
        </div>
        <dl class="mk-states">
          <div class="mk-state mk-state--locked">
            <dt>Locked</dt>
            <dd>Where every game starts. Buzzers are off. Players can join, leave or switch teams.</dd>
          </div>
          <div class="mk-state mk-state--open">
            <dt>Open</dt>
            <dd>The host opens the floor and anyone can buzz. Teams are frozen until the round is over.</dd>
          </div>
          <div class="mk-state mk-state--buzzed">
            <dt>Buzzed</dt>
            <dd>Someone got there first. Every buzzer locks, and the host sees the winning player and their team.</dd>
          </div>
        </dl>
        <ul class="mk-facts">
          <li><strong>No downloads.</strong> It runs in the browser on phones, tablets and computers.</li>
          <li><strong>No accounts.</strong> Hosts get a private link. Players type a name.</li>
          <li><strong>Teams and points.</strong> Custom team names, and a running score the whole room can see.</li>
          <li><strong>Nothing lingers.</strong> Games are deleted automatically a day or two after they are created.</li>
        </ul>
      </section>

      <section class="mk-backing" aria-labelledby="backing-heading">
        <h2 id="backing-heading" class="mk-h2">Free, and built by one person.</h2>
        <p class="mk-body">
          Trivia Buzzer costs nothing to use. If it made your trivia night easier,
          you can help cover the servers.
        </p>
        <a href="/support" class="mk-btn mk-btn--ink">Support development</a>
      </section>
    </main>
    """
  end

  defp create_game_error(changeset) do
    case changeset.errors[:name] do
      {_message, opts} ->
        case opts[:validation] do
          :required -> "Please enter a game name"
          :length -> "Game names can be at most 100 characters long"
          _ -> "Failed to create game"
        end

      nil ->
        "Failed to create game"
    end
  end
end
