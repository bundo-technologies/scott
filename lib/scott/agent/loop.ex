defmodule Scott.Agent.Loop do
  @moduledoc false

  alias Scott.LLM.Message

  @max_steps 30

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
      on_event: on_event
    }

    emit(state, %{type: :run_started, mode: mode, provider: provider, model: model})
    step(state, 0)
  end

  defp step(%{messages: messages} = state, n) when n >= @max_steps do
    emit(state, %{type: :error, message: "max steps reached"})
    {:ok, messages, %{stop_reason: "max_steps"}}
  end

  defp step(state, n) do
    emit(state, %{type: :status, status: "thinking", step: n + 1})

    request = %{
      model: state.model,
      provider: state.provider,
      messages: state.messages,
      tools: state.tools
    }

    on_delta = fn text -> emit(state, %{type: :assistant_delta, content: text}) end

    case Scott.LLM.Router.complete(request, config: state.config, on_delta: on_delta, provider_module: state[:provider_module]) do
      {:ok, resp} ->
        assistant = Message.assistant(resp.content, resp.tool_calls)
        messages = state.messages ++ [assistant]
        emit(state, %{type: :assistant_done, content: resp.content || "", tool_calls: resp.tool_calls || [], stop_reason: resp.stop_reason})

        if resp.tool_calls == [] do
          emit(state, %{type: :completed, stop_reason: resp.stop_reason})
          {:ok, messages, resp}
        else
          messages = run_tools(resp.tool_calls, messages, state)
          step(%{state | messages: messages}, n + 1)
        end

      {:error, err} ->
        emit(state, %{type: :error, error: err})
        {:error, err}
    end
  end

  defp run_tools(tool_calls, messages, state) do
    Enum.reduce(tool_calls, messages, fn tc, acc ->
      emit(state, %{type: :tool_start, id: tc.id, name: tc.name, args: tc.args})

      result =
        case Scott.Tools.Registry.execute(tc.name, tc.args, state.tool_ctx) do
          {:ok, output} -> {:ok, output}
          {:error, err} -> {:error, format_err(err)}
        end

      output = case result do
        {:ok, value} -> value
        {:error, err} -> "ERROR: #{err}"
      end

      emit(state, %{type: :tool_result, id: tc.id, name: tc.name, ok: match?({:ok, _}, result), result: output})
      acc ++ [Message.tool_result(tc.id, tc.name, output)]
    end)
  end

  defp emit(state, event), do: state.on_event.(event)

  defp format_err(err) when is_binary(err), do: err
  defp format_err(err), do: inspect(err)
end
