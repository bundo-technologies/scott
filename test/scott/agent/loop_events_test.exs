defmodule Scott.Agent.LoopEventsTest do
  use ExUnit.Case, async: true

  defmodule DeltaToolProvider do
    @behaviour Scott.LLM.Provider
    def name, do: "delta_mock"

    def complete(request, opts) do
      on_delta = Keyword.get(opts, :on_delta)
      msgs = request[:messages] || []
      tool_done? = Enum.any?(msgs, fn m -> (m[:role] || m["role"]) == "tool" end)

      if tool_done? do
        if is_function(on_delta, 1), do: on_delta.("done")
        {:ok, %{content: "done", tool_calls: [], stop_reason: "stop", usage: nil}}
      else
        if is_function(on_delta, 1), do: on_delta.("hi")

        {:ok,
         %{
           content: "hi",
           tool_calls: [%{id: "call_1", name: "read_file", args: %{"path" => "a.txt"}}],
           stop_reason: "tool_calls",
           usage: nil
         }}
      end
    end
  end

  test "emits deltas, tool events, and completion" do
    dir = Path.join(System.tmp_dir!(), "scott-loop-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "a.txt"), "hello\n")
    config = Scott.Config.load(dir, %{"mode" => "build", "provider" => "mock"})

    {:ok, collector} = Agent.start_link(fn -> [] end)
    on_event = fn ev -> Agent.update(collector, fn evs -> evs ++ [ev] end) end

    {:ok, messages, resp} =
      Scott.Agent.Loop.run([Scott.LLM.Message.user("read a.txt")],
        config: config,
        cwd: dir,
        mode: "build",
        provider: "mock",
        provider_module: DeltaToolProvider,
        approver: fn _, _ -> :allow end,
        on_event: on_event
      )

    events = Agent.get(collector, & &1)
    Agent.stop(collector)

    assert resp.content == "done"
    assert Enum.any?(messages, fn m -> (m[:role] || m["role"]) == "tool" end)

    types = Enum.map(events, & &1.type)
    assert :run_started in types
    assert :assistant_delta in types
    assert :tool_start in types
    assert :tool_result in types
    assert :assistant_done in types
    assert :completed in types

    deltas = events |> Enum.filter(&(&1.type == :assistant_delta)) |> Enum.map(& &1.content)
    assert "hi" in deltas
    assert "done" in deltas

    tool_start = Enum.find(events, &(&1.type == :tool_start))
    assert tool_start.name == "read_file"
    assert tool_start.id == "call_1"

    tool_result = Enum.find(events, &(&1.type == :tool_result))
    assert tool_result.ok == true
    assert tool_result.result =~ "hello"
  end
end
