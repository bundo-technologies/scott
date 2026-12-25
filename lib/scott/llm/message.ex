defmodule Scott.LLM.Message do
  @moduledoc false

  def system(text), do: %{role: "system", content: text}
  def user(text), do: %{role: "user", content: text}

  def assistant(text, tool_calls \\ []) do
    base = %{role: "assistant", content: text || ""}
    if tool_calls == [], do: base, else: Map.put(base, :tool_calls, tool_calls)
  end

  def tool_result(tool_call_id, name, output) do
    %{role: "tool", tool_call_id: tool_call_id, name: name, content: output}
  end

  def tool_call(id, name, args) when is_map(args) do
    %{id: id, name: name, args: args}
  end
end
