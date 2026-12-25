defmodule Scott.LLM.Anthropic do
  @behaviour Scott.LLM.Provider

  @impl true
  def name, do: "anthropic"

  @impl true
  def complete(request, opts \\ []) do
    config = Keyword.fetch!(opts, :config)
    base_url = get(config, ["anthropic", "base_url"]) || "https://api.anthropic.com"
    api_key = get(config, ["anthropic", "api_key"])
    version = get(config, ["anthropic", "version"]) || "2023-06-01"
    model = request[:model] || get(config, ["anthropic", "model"]) || "claude-sonnet-4-20250514"
    on_delta = Keyword.get(opts, :on_delta)

    if is_nil(api_key) or api_key == "" do
      {:error, %{provider: name(), message: "missing Anthropic API key (SCOTT_ANTHROPIC_API_KEY)"}}
    else
      {system, messages} = split_system(request[:messages] || [])
      body =
        %{
          model: model,
          max_tokens: request[:max_tokens] || 4096,
          messages: encode_messages(messages)
        }
        |> maybe_put(:system, system)
        |> maybe_put(:tools, encode_tools(request[:tools] || []))
        |> maybe_put(:temperature, request[:temperature])

      headers = [
        {"x-api-key", api_key},
        {"anthropic-version", version},
        {"content-type", "application/json"}
      ]

      if is_function(on_delta, 1) do
        stream_complete(url(base_url, "/v1/messages"), body, headers, on_delta)
      else
        case Req.post(url(base_url, "/v1/messages"), json: body, headers: headers, receive_timeout: 120_000) do
          {:ok, %{status: status, body: body}} when status in 200..299 -> {:ok, normalize_response(body)}
          {:ok, %{status: status, body: body}} -> {:error, %{provider: name(), status: status, message: error_message(body)}}
          {:error, err} -> {:error, %{provider: name(), message: inspect(err)}}
        end
      end
    end
  end

  defp stream_complete(url, body, headers, on_delta) do
    req = Finch.build(:post, url, headers, JSON.encode!(Map.put(body, :stream, true)))
    acc = %{content: "", tool_calls: %{}, finish_reason: nil, buffer: "", status: nil, current_block: nil, current_index: nil}

    result = Finch.stream(req, Req.Finch, acc, fn
      {:status, status}, acc -> Map.put(acc, :status, status)
      {:headers, _}, acc -> acc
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
      {:error, err, _acc} -> {:error, %{provider: name(), message: inspect(err)}}
      {:error, err} -> {:error, %{provider: name(), message: inspect(err)}}
    end
  end

  defp handle_sse_data(data, on_delta, acc) do
    lines = String.split(data, "\n")
    {complete, [last]} = Enum.split(lines, -1)
    acc = Enum.reduce(complete, %{acc | buffer: ""}, fn line, acc -> handle_sse_line(String.trim(line), on_delta, acc) end)
    %{acc | buffer: last}
  end

  defp handle_sse_line("", _on_delta, acc), do: acc
  defp handle_sse_line("event: " <> _event, _on_delta, acc), do: acc
  defp handle_sse_line("data: " <> payload, on_delta, acc) do
    case JSON.decode(payload) do
      {:ok, event} -> apply_stream_event(event, on_delta, acc)
      _ -> acc
    end
  end
  defp handle_sse_line(_, _on_delta, acc), do: acc

  defp apply_stream_event(%{"type" => "content_block_start"} = event, _on_delta, acc) do
    idx = event["index"]
    block = event["content_block"] || %{}
    case block["type"] do
      "tool_use" ->
        tc = %{id: block["id"], name: block["name"], args: ""}
        %{acc | tool_calls: Map.put(acc.tool_calls, idx, tc), current_block: :tool_use, current_index: idx}
      "text" ->
        %{acc | current_block: :text, current_index: idx}
      _ -> acc
    end
  end

  defp apply_stream_event(%{"type" => "content_block_delta"} = event, on_delta, acc) do
    delta = event["delta"] || %{}
    idx = event["index"]
    case delta["type"] do
      "text_delta" ->
        text = delta["text"] || ""
        if text != "", do: on_delta.(text)
        %{acc | content: acc.content <> text}
      "input_json_delta" ->
        partial = delta["partial_json"] || ""
        tc = Map.get(acc.tool_calls, idx, %{id: nil, name: nil, args: ""})
        %{acc | tool_calls: Map.put(acc.tool_calls, idx, %{tc | args: tc.args <> partial})}
      _ -> acc
    end
  end

  defp apply_stream_event(%{"type" => "message_delta"} = event, _on_delta, acc) do
    delta = event["delta"] || %{}
    stop = delta["stop_reason"] || acc.finish_reason
    %{acc | finish_reason: stop}
  end

  defp apply_stream_event(%{"type" => "message_stop"}, _on_delta, acc), do: acc
  defp apply_stream_event(_event, _on_delta, acc), do: acc

  defp split_system(messages) do
    {system_msgs, rest} = Enum.split_with(messages, fn m -> (m[:role] || m["role"]) == "system" end)
    system =
      system_msgs
      |> Enum.map(fn m -> m[:content] || m["content"] || "" end)
      |> Enum.join("\n\n")
      |> case do
        "" -> nil
        s -> s
      end
    {system, rest}
  end

  defp encode_messages(messages) do
    messages |> Enum.map(&encode_message/1) |> merge_adjacent_roles()
  end

  defp encode_message(%{role: "assistant"} = msg) do
    text = msg[:content] || msg["content"] || ""
    tool_calls = msg[:tool_calls] || msg["tool_calls"] || []
    blocks =
      []
      |> then(fn b -> if text != "", do: b ++ [%{type: "text", text: text}], else: b end)
      |> then(fn b ->
        b ++ Enum.map(tool_calls, fn tc ->
          %{type: "tool_use", id: tc[:id] || tc["id"], name: tc[:name] || tc["name"], input: tc[:args] || tc["args"] || %{}}
        end)
      end)
    %{role: "assistant", content: if(blocks == [], do: [%{type: "text", text: ""}], else: blocks)}
  end

  defp encode_message(%{role: "tool"} = msg) do
    %{role: "user", content: [%{type: "tool_result", tool_use_id: msg[:tool_call_id] || msg["tool_call_id"], content: to_string(msg[:content] || msg["content"] || "")}]}
  end

  defp encode_message(msg) when is_map(msg) do
    role = msg[:role] || msg["role"] || "user"
    content = msg[:content] || msg["content"] || ""
    %{role: role, content: content}
  end

  defp encode_message(_), do: %{role: "user", content: ""}

  defp merge_adjacent_roles([]), do: []
  defp merge_adjacent_roles([first | rest]) do
    Enum.reduce(rest, [first], fn msg, acc ->
      [prev | tail] = acc
      if prev.role == msg.role and is_list(prev.content) and is_list(msg.content) do
        [%{prev | content: prev.content ++ msg.content} | tail]
      else
        [msg | acc]
      end
    end)
    |> Enum.reverse()
  end

  defp encode_tools([]), do: nil
  defp encode_tools(tools) do
    Enum.map(tools, fn tool ->
      %{name: tool[:name] || tool["name"], description: tool[:description] || tool["description"] || "", input_schema: tool[:input_schema] || tool["input_schema"] || %{"type" => "object", "properties" => %{}}}
    end)
  end

  defp normalize_response(body) do
    blocks = body["content"] || []
    text = blocks |> Enum.filter(&(&1["type"] == "text")) |> Enum.map(&(&1["text"] || "")) |> Enum.join("")
    tool_calls = blocks |> Enum.filter(&(&1["type"] == "tool_use")) |> Enum.map(fn b -> %{id: b["id"], name: b["name"], args: b["input"] || %{}} end)
    %{content: text, tool_calls: tool_calls, stop_reason: body["stop_reason"], usage: body["usage"]}
  end

  defp maybe_put(map, _k, nil), do: map
  defp maybe_put(map, k, v), do: Map.put(map, k, v)
  defp error_message(body) when is_map(body), do: get_in(body, ["error", "message"]) || inspect(body)
  defp error_message(body), do: inspect(body)
  defp url(base, path), do: String.trim_trailing(base, "/") <> path
  defp get(config, path), do: Scott.Config.get(config, path)
end
