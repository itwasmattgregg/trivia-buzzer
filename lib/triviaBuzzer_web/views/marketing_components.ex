defmodule TriviaBuzzerWeb.MarketingComponents do
  @moduledoc """
  Function components shared by the marketing pages (`/` and `/support`).
  """
  use Phoenix.Component

  @doc """
  Top bar with the wordmark and the marketing navigation.

  `current` is `"home"` or `"support"` and marks the active link.
  """
  def site_header(assigns) do
    ~H"""
    <a href="#main-content" class="mk-skip">Skip to main content</a>
    <header class="mk-top">
      <a href="/" class="mk-wordmark" aria-current={if @current == "home", do: "page"}>
        <span class="mk-wordmark__dot" aria-hidden="true"></span>
        <span>Trivia Buzzer</span>
      </a>
      <nav class="mk-nav" aria-label="Site">
        <a href="/#try">Try a round</a>
        <a href="/#how">How it works</a>
        <a href="/support" aria-current={if @current == "support", do: "page"}>Support</a>
      </nav>
    </header>
    """
  end
end
