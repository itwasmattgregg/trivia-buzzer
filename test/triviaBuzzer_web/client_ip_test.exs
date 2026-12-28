defmodule TriviaBuzzerWeb.ClientIPTest do
  use ExUnit.Case, async: true

  alias TriviaBuzzerWeb.ClientIP

  test "without trusted proxies the peer address is used" do
    assert ClientIP.resolve(["6.6.6.6"], "10.0.0.1", 0) == "10.0.0.1"
  end

  test "one proxy: the last entry is the client" do
    assert ClientIP.resolve(["203.0.113.7"], "10.0.0.1", 1) == "203.0.113.7"
  end

  test "entries the client sent itself are ignored" do
    assert ClientIP.resolve(["6.6.6.6, 203.0.113.7"], "10.0.0.1", 1) == "203.0.113.7"

    assert ClientIP.resolve(["6.6.6.6, 203.0.113.7, 198.51.100.2"], "10.0.0.1", 2) ==
             "203.0.113.7"
  end

  test "several headers are read as one list" do
    assert ClientIP.resolve(["6.6.6.6", "203.0.113.7, 198.51.100.2"], "10.0.0.1", 2) ==
             "203.0.113.7"
  end

  test "a shorter chain than expected falls back to its first entry, then the peer" do
    assert ClientIP.resolve(["203.0.113.7"], "10.0.0.1", 2) == "203.0.113.7"
    assert ClientIP.resolve([], "10.0.0.1", 2) == "10.0.0.1"
    assert ClientIP.resolve([" , "], "10.0.0.1", 1) == "10.0.0.1"
  end
end
