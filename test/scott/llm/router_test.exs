defmodule Scott.LLM.RouterTest do
  use ExUnit.Case, async: true

  defmodule MockProvider do
    @behaviour Scott.LLM.Provider
    def name, do: "mock"
    def complete(request, opts) do
      {:ok,
       %{
         content: "ok:" <> (request[:model] || "nil"),
         tool_calls: [],
         stop_reason: "stop",
         usage: nil,
         saw_config: Keyword.has_key?(opts, :config)
       }}
    end
  end

  test "uses provider_module when provided" do
    config = Scott.Config.load(System.tmp_dir!(), %{})

    assert {:ok, resp} =
             Scott.LLM.Router.complete(%{model: "m1", provider: "anything"},
               config: config,
               provider_module: MockProvider
             )

    assert resp.content == "ok:m1"
    assert resp.saw_config == true
  end

  test "returns error for unknown provider without provider_module" do
    config = Scott.Config.load(System.tmp_dir!(), %{"provider" => "nope"})

    assert {:error, {:unknown_provider, "nope"}} =
             Scott.LLM.Router.complete(%{provider: "nope"}, config: config)
  end
end
