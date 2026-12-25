defmodule Scott.LLM.OpenAICompat do
  @behaviour Scott.LLM.Provider

  @impl true
  def name, do: "openai"

  @impl true
  def complete(request, opts \\ []) do
    config = Keyword.fetch!(opts, :config)
    provider = Keyword.get(opts, :provider_name, request[:provider] || Scott.Config.provider(config))
    pconf = provider_config(config, provider)
    base_url = pconf["base_url"] || get(config, ["openai", "base_url"]) || "https://api.openai.com/v1"
    api_key = pconf["api_key"] || get(config, ["openai", "api_key"])
    model = request[:model] || pconf["model"] || get(config, ["openai", "model"]) || "gpt-4.1-mini"
    on_delta = Keyword.get(opts, :on_delta)

    if is_nil(api_key) or api_key == "" do
      {:error, %{provider: name(), message: "missing OpenAI API key (SCOTT_OPENAI_API_KEY)"}}
    else
      body =
        %{
          model: model,
          messages: encode_messages(request[:messages] || []),
          tools: encode_tools(request[:tools] || [])
        }
        |> maybe_put(:temperature, request[:temperature])
        |> maybe_put(:max_tokens, request[:max_tokens])
        |> compact_tools()

      headers =
        [
          {"authorization", "Bearer #{api_key}"},
          {"content-type", "application/json"}
        ] ++ extra_headers(config, base_url)

      if is_function(on_delta, 1) do
        stream_complete(url(base_url, "/chat/completions"), body, headers, on_delta)
      else
        case Req.post(url(base_url, "/chat/completions"), json: body, headers: headers, receive_timeout: 120_000) do
          {:ok, %{status: status, body: body}} when status in 200..299 -> {:ok, normalize_response(body)}
          {:ok, %{status: status, body: body}} -> {:error, %{provider: name(), status: status, message: error_message(body)}}
          {:error, err} -> {:error, %{provider: name(), message: inspect(err)}}
        end
      end
    end
  end

  defp stream_complete(url, body, headers, on_delta) do
    body = Map.put(body, :stream, true)
    req = Finch.build(:post, url, headers, JSON.encode!(body))

    acc = %{content: "", tool_calls: %{}, finish_reason: nil, buffer: "", status: nil}

    result =
      Finch.stream(req, Req.Finch, acc, fn
        {:status, status}, acc -> Map.put(acc, :status, status)
        {:headers, _headers}, acc -> acc
        {:data, data}, acc -> handle_sse_data(acc.buffer <> data, on_delta, acc)
      end)

    case result do
      {:ok, %{status: status}} when is_integer(status) and status >= 400 ->
        {:error, %{provider: name(), status: status, message: "stream request failed"}}
      {:ok, acc} ->
        acc = handle_sse_data(acc.buffer <> "\n", on_delta, %{acc | buffer: ""})
        tool_calls =
          acc.tool_calls
          |> Enum.sort_by(fn {idx, _} -> idx end)
          |> Enum.map(fn {_idx, tc} ->
            args = case JSON.decode(tc.args || "{}") do
              {:ok, map} when is_map(map) -> map
              _ -> %{"_raw" => tc.args || ""}
            end
            %{id: tc.id || "call_#{System.unique_integer([:positive])}", name: tc.name, args: args}
          end)
        {:ok, %{content: acc.content, tool_calls: tool_calls, stop_reason: acc.finish_reason, usage: nil}}
      {:error, err, _acc} ->
        {:error, %{provider: name(), message: inspect(err)}}
      {:error, err} ->
        {:error, %{provider: name(), message: inspect(err)}}
    end
  end

  defp handle_sse_data(data, on_delta, acc) do
    lines = String.split(data, "\n")
    {complete, [last]} = Enum.split(lines, -1)
    acc = Enum.reduce(complete, %{acc | buffer: ""}, fn line, acc -> handle_sse_line(String.trim(line), on_delta, acc) end)
    %{acc | buffer: last}
  end

  defp handle_sse_line("", _on_delta, acc), do: acc
  defp handle_sse_line("data: [DONE]", _on_delta, acc), do: acc
  defp handle_sse_line("data: " <> payload, on_delta, acc) do
    case JSON.decode(payload) do
      {:ok, event} -> apply_stream_event(event, acc, on_delta)
      _ -> acc
    end
  end
  defp handle_sse_line(_line, _on_delta, acc), do: acc

  defp apply_stream_event(event, acc, on_delta) do
    choice = get_in(event, ["choices", Access.at(0)]) || %{}
    delta = choice["delta"] || %{}
    finish = choice["finish_reason"]

    acc = if finish, do: %{acc | finish_reason: finish}, else: acc

    acc = case delta["content"] do
      text when is_binary(text) and text != "" ->
        on_delta.(text)
        %{acc | content: acc.content <> text}
      _ -> acc
    end

    tool_calls = delta["tool_calls"] || []
    Enum.reduce(tool_calls, acc, fn tc, a ->
      idx = tc["index"] || 0
      existing = Map.get(a.tool_calls, idx, %{id: nil, name: nil, args: ""})
      fun = tc["function"] || %{}
      updated = %{
        id: tc["id"] || existing.id,
        name: fun["name"] || existing.name,
        args: existing.args <> (fun["arguments"] || "")
      }
      %{a | tool_calls: Map.put(a.tool_calls, idx, updated)}
    end)
  end

  defp encode_messages(messages) do
    Enum.map(messages, fn msg ->
      role = msg[:role] || msg["role"]
      content = msg[:content] || msg["content"] || ""

      case role do
        "tool" ->
          %{role: "tool", tool_call_id: msg[:tool_call_id] || msg["tool_call_id"], content: to_string(content)}

        "assistant" ->
          base = %{role: "assistant", content: content}
          tool_calls = msg[:tool_calls] || msg["tool_calls"] || []
          if tool_calls == [], do: base, else: Map.put(base, :tool_calls, Enum.map(tool_calls, &encode_tool_call/1))

        _ ->
          %{role: role, content: content}
      end
    end)
  end

  defp encode_tool_call(tc) do
    args = tc[:args] || tc["args"] || %{}
    %{id: tc[:id] || tc["id"], type: "function", function: %{name: tc[:name] || tc["name"], arguments: JSON.encode!(args)}}
  end

  defp encode_tools([]), do: []
  defp encode_tools(tools) do
    Enum.map(tools, fn tool ->
      %{type: "function", function: %{name: tool[:name] || tool["name"], description: tool[:description] || tool["description"] || "", parameters: tool[:input_schema] || tool["input_schema"] || %{"type" => "object", "properties" => %{}}}}
    end)
  end

  defp normalize_response(body) do
    choice = get_in(body, ["choices", Access.at(0)]) || %{}
    message = choice["message"] || %{}
    content = message["content"] || ""
    tool_calls = (message["tool_calls"] || []) |> Enum.map(&normalize_tool_call/1)
    %{content: content, tool_calls: tool_calls, stop_reason: choice["finish_reason"], usage: body["usage"]}
  end

  defp normalize_tool_call(tc) do
    fun = tc["function"] || %{}
    args_raw = fun["arguments"] || "{}"
    args = case JSON.decode(args_raw) do
      {:ok, map} when is_map(map) -> map
      _ -> %{"_raw" => args_raw}
    end
    %{id: tc["id"] || "call_#{System.unique_integer([:positive])}", name: fun["name"], args: args}
  end

  defp compact_tools(body), do: if(body.tools == [], do: Map.delete(body, :tools), else: body)
  defp maybe_put(map, _k, nil), do: map
  defp maybe_put(map, k, v), do: Map.put(map, k, v)
  defp error_message(body) when is_map(body), do: get_in(body, ["error", "message"]) || inspect(body)
  defp error_message(body), do: inspect(body)
  defp url(base, path), do: String.trim_trailing(base, "/") <> path

  defp extra_headers(config, base_url) do
    headers = []
    headers =
      case get(config, ["openai", "session_id"]) || System.get_env("SCOTT_OPENCODE_SESSION") do
        nil -> headers
        "" -> headers
        v -> [{"x-opencode-session", v} | headers]
      end

    if String.contains?(base_url, "opencode.ai") and not Enum.any?(headers, fn {k, _} -> k == "x-opencode-session" end) do
      [{"x-opencode-session", "scott-" <> Base.url_encode64(:crypto.strong_rand_bytes(6), padding: false)} | headers]
    else
      headers
    end
  end

  defp provider_config(config, provider) do
    providers = Scott.Config.get(config, ["providers"]) || %{}
    p = Map.get(providers, provider) || %{}
    if provider == "openai", do: Map.merge(%{"base_url" => Scott.Config.get(config, ["openai", "base_url"]), "api_key" => Scott.Config.get(config, ["openai", "api_key"]), "model" => Scott.Config.get(config, ["openai", "model"])}, p), else: p
  end

  defp get(config, path), do: Scott.Config.get(config, path)
end
