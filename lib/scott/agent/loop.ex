defmodule Scott.Agent.Loop do
  @moduledoc false

  alias Scott.LLM.Message

  @max_steps 30
  @max_context_messages 20
  @keep_last_messages 10

  @doc """
  Compacts a list of messages by summarizing older ones, keeping the system
  message and the last N messages. Returns the compacted message list.
  """
  def compact_messages(messages) when is_list(messages) do
    if length(messages) <= 2 do
      messages
    else
      system = hd(messages)
      msg_count = length(messages)
      recent = Enum.drop(messages, max(msg_count - @keep_last_messages, 0))

      to_summarize =
        messages
        |> Enum.drop(1)
        |> Enum.take(max(msg_count - 1 - @keep_last_messages, 0))

      summary = summarize_messages(to_summarize)

      [system, Message.system("Context summary (earlier conversation): #{summary}")] ++ recent
    end
  end

  def run(messages, opts \\ []) do
    config = Keyword.fetch!(opts, :config)
    cwd = Keyword.get(opts, :cwd, File.cwd!())
    mode = Keyword.get(opts, :mode, Scott.Config.mode(config))
    approver = Keyword.get(opts, :approver)
    on_event = Keyword.get(opts, :on_event, fn _ -> :ok end)
    model = Keyword.get(opts, :model, Scott.Config.model(config))
    provider = Keyword.get(opts, :provider, Scott.Config.provider(config))

    system = Message.system(Scott.Agent.Prompt.system(config, cwd))
    tool_ctx = %{cwd: cwd, config: config, mode: mode, approver: approver}
    tools = Scott.Tools.Registry.specs_for_mode(mode)

    state = %{
      messages: [system | messages],
      config: config,
      cwd: cwd,
      mode: mode,
      model: model,
      provider: provider,
      provider_module: Keyword.get(opts, :provider_module),
      tools: tools,
      tool_ctx: tool_ctx,
      on_event: on_event,
      started_at: System.system_time(:millisecond),
      total_usage: %{"prompt_tokens" => 0, "completion_tokens" => 0, "total_tokens" => 0}
    }

    emit(state, %{type: :run_started, mode: mode, provider: provider, model: model})
    step(state, 0)
  end

  defp step(%{messages: messages, total_usage: total_usage} = state, n) when n >= @max_steps do
    emit(state, %{type: :error, message: "max steps reached"})
    {:ok, messages, %{stop_reason: "max_steps", usage: total_usage}}
  end

  defp step(state, n) do
    state = maybe_compact_context(state)

    emit(state, %{type: :status, status: "thinking", step: n + 1})

    request = %{
      model: state.model,
      provider: state.provider,
      messages: state.messages,
      tools: state.tools
    }

    on_delta = fn text -> emit(state, %{type: :assistant_delta, content: text}) end

    case Scott.LLM.Router.complete(request,
           config: state.config,
           on_delta: on_delta,
           provider_module: state[:provider_module]
         ) do
      {:ok, resp} ->
        assistant = Message.assistant(resp.content, resp.tool_calls)
        messages = state.messages ++ [assistant]

        # Accumulate token usage
        usage = resp.usage || %{}

        total_usage =
          %{
            "prompt_tokens" =>
              (state.total_usage["prompt_tokens"] || 0) + (usage["prompt_tokens"] || 0),
            "completion_tokens" =>
              (state.total_usage["completion_tokens"] || 0) + (usage["completion_tokens"] || 0),
            "total_tokens" =>
              (state.total_usage["total_tokens"] || 0) + (usage["total_tokens"] || 0)
          }

        emit(state, %{type: :token_usage, usage: total_usage})

        emit(state, %{
          type: :assistant_done,
          content: resp.content || "",
          tool_calls: resp.tool_calls || [],
          stop_reason: resp.stop_reason
        })

        if resp.tool_calls == [] do
          emit(state, %{type: :completed, stop_reason: resp.stop_reason})
          {:ok, messages, %{resp | usage: total_usage}}
        else
          messages = run_tools(resp.tool_calls, messages, state)
          step(%{state | messages: messages, total_usage: total_usage}, n + 1)
        end

      {:error, err} ->
        emit(state, %{type: :error, error: err})
        {:error, err}
    end
  end

  defp maybe_compact_context(state) do
    if length(state.messages) > @max_context_messages do
      system = hd(state.messages)
      msg_count = length(state.messages)
      recent = Enum.drop(state.messages, max(msg_count - @keep_last_messages, 0))

      to_summarize =
        state.messages
        |> Enum.drop(1)
        |> Enum.take(max(msg_count - 1 - @keep_last_messages, 0))

      summary = summarize_messages(to_summarize)

      compacted =
        [system, Message.system("Context summary (earlier conversation): #{summary}")] ++ recent

      emit(state, %{type: :context_compacted, from: length(to_summarize), to: length(compacted)})
      %{state | messages: compacted}
    else
      state
    end
  end

  defp summarize_messages(messages) do
    Enum.map_join(messages, "; ", fn
      %{role: "user", content: c} ->
        "user: #{truncate_msg(c)}"

      %{role: "assistant", content: c} ->
        "assistant: #{truncate_msg(c)}"

      %{role: "tool", name: n, content: c} ->
        "tool #{n}: #{truncate_msg(c)}"

      _ ->
        ""
    end)
  end

  defp truncate_msg(c) when is_binary(c), do: String.slice(c, 0, 120)
  defp truncate_msg(c), do: inspect(c) |> String.slice(0, 120)

  defp run_tools(tool_calls, messages, state) do
    Enum.reduce(tool_calls, messages, fn tc, acc ->
      emit(state, %{type: :tool_start, id: tc.id, name: tc.name, args: tc.args})

      result =
        case Scott.Tools.Registry.execute(tc.name, tc.args, state.tool_ctx) do
          {:ok, output} -> {:ok, output}
          {:error, err} -> {:error, format_err(err)}
        end

      output =
        case result do
          {:ok, value} -> value
          {:error, err} -> "ERROR: #{err}"
        end

      emit(state, %{
        type: :tool_result,
        id: tc.id,
        name: tc.name,
        ok: match?({:ok, _}, result),
        result: output
      })

      acc ++ [Message.tool_result(tc.id, tc.name, output)]
    end)
  end

  defp emit(state, event) do
    enriched =
      Map.put_new(event, :timestamp, System.system_time(:millisecond))
      |> Map.put_new(:elapsed_ms, System.system_time(:millisecond) - state.started_at)

    state.on_event.(enriched)
  end

  defp format_err(err) when is_binary(err), do: err
  defp format_err(err), do: inspect(err)
end
