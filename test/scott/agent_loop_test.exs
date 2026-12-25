defmodule Scott.AgentLoopTest do
  use ExUnit.Case, async: true

  defmodule MockProvider do
    @behaviour Scott.LLM.Provider
    def name, do: "mock"
    def complete(request, _opts) do
      msgs = request[:messages] || []
      if Enum.any?(msgs, fn m -> (m[:role] || m["role"]) == "tool" end) do
        {:ok, %{content: "done", tool_calls: [], stop_reason: "stop", usage: nil}}
      else
        {:ok, %{content: "", tool_calls: [%{id: "call_1", name: "read_file", args: %{"path" => "a.txt"}}], stop_reason: "tool_calls", usage: nil}}
      end
    end
  end

  test "loop executes tool call then completes" do
    dir = Path.join(System.tmp_dir!(), "scott-loop-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "a.txt"), "hello\n")
    config = Scott.Config.load(dir, %{"mode" => "build", "provider" => "mock"})

    {:ok, messages, resp} =
      Scott.Agent.Loop.run([Scott.LLM.Message.user("read a.txt")],
        config: config,
        cwd: dir,
        mode: "build",
        provider: "mock",
        provider_module: MockProvider,
        approver: fn _, _ -> :allow end,
        on_event: fn _ -> :ok end
      )

    assert resp.content == "done"
    assert Enum.any?(messages, fn m -> (m[:role] || m["role"]) == "tool" end)
  end
end
