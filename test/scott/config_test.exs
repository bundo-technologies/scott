defmodule Scott.ConfigTest do
  use ExUnit.Case, async: true

  test "defaults to build/openai" do
    config = Scott.Config.load("/tmp", %{})
    assert Scott.Config.mode(config) == "build"
    assert Scott.Config.provider(config) == "openai"
  end

  test "overrides apply" do
    config = Scott.Config.load("/tmp", %{"mode" => "plan", "provider" => "anthropic"})
    assert Scott.Config.mode(config) == "plan"
    assert Scott.Config.provider(config) == "anthropic"
  end

  test "permission defaults" do
    config = Scott.Config.load("/tmp", %{})
    assert Scott.Config.permission(config, "read_file") == "allow"
    assert Scott.Config.permission(config, "bash") == "ask"
  end
end
