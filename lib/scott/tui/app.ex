defmodule Scott.TUI.App do
  use TermUI.Elm

  alias TermUI.{Command, Event, Frame, Style}
  alias TermUI.Widget.{TextInput, Viewport, DiffViewer}

  def init(opts) do
    dims = Keyword.get(opts, :dimensions, {80, 24})
    ctx = Keyword.get(opts, :context, %{})
    cwd = ctx[:cwd] || File.cwd!()
    config = ctx[:config] || Scott.Config.load(cwd)
    cli_opts = ctx[:opts] || []
    session_id = cli_opts[:resume] || Scott.Session.Server.new_id()
    messages = load_resume(cwd, cli_opts[:resume])

    %{
      dimensions: dims,
      cwd: cwd,
      config: config,
      mode: cli_opts[:mode] || Scott.Config.mode(config),
      provider: cli_opts[:provider] || Scott.Config.provider(config),
      model: cli_opts[:model] || Scott.Config.model(config),
      session_id: session_id,
      input: TextInput.init(placeholder: "Ask Scott..."),
      viewport: Viewport.init(content: chat_rows(messages, [], 80), scrollbars: :vertical),
      messages: messages,
      tool_log: [],
      status: "ready",
      busy: false,
      pending_permission: nil,
      partial: "",
      diff_view: nil
    }
  end

  def event_to_msg(%Event.Resize{width: w, height: h}, _state), do: {:msg, {:resize, w, h}}
  def event_to_msg(%Event.Key{key: :escape}, _state), do: {:msg, :quit}
  def event_to_msg(%Event.Key{key: :page_up}, _state), do: {:msg, {:scroll, -10}}
  def event_to_msg(%Event.Key{key: :page_down}, _state), do: {:msg, {:scroll, 10}}

  def event_to_msg(%Event.Key{key: :up}, %{busy: busy, pending_permission: p})
      when busy or not is_nil(p), do: {:msg, {:scroll, -1}}

  def event_to_msg(%Event.Key{key: :down}, %{busy: busy, pending_permission: p})
      when busy or not is_nil(p), do: {:msg, {:scroll, 1}}

  def event_to_msg(event, %{pending_permission: p}) when not is_nil(p) do
    case event do
      %Event.Text{text: text} ->
        {:msg, {:permission_answer, String.downcase(String.trim(text))}}

      %Event.Key{key: key} when is_binary(key) ->
        {:msg, {:permission_answer, String.downcase(String.trim(key))}}

      _ ->
        :ignore
    end
  end

  def event_to_msg(event, %{busy: true}), do: scroll_or_ignore(event)

  def event_to_msg(event, _state) do
    case event do
      %Event.Text{} -> {:msg, {:input_event, event}}
      %Event.Key{key: :enter} -> {:msg, {:input_event, event}}
      %Event.Key{key: :backspace} -> {:msg, {:input_event, event}}
      %Event.Key{key: :delete} -> {:msg, {:input_event, event}}
      %Event.Key{key: :left} -> {:msg, {:input_event, event}}
      %Event.Key{key: :right} -> {:msg, {:input_event, event}}
      %Event.Key{key: :home} -> {:msg, {:input_event, event}}
      %Event.Key{key: :end} -> {:msg, {:input_event, event}}
      %Event.Key{key: :space} -> {:msg, {:input_event, %Event.Text{text: " "}}}
      %Event.Key{key: key} when is_binary(key) -> {:msg, {:input_event, %Event.Text{text: key}}}
      %Event.Paste{} -> {:msg, {:input_event, event}}
      %Event.Mouse{} -> {:msg, {:viewport_event, event}}
      _ -> :ignore
    end
  end

  defp scroll_or_ignore(%Event.Mouse{} = event), do: {:msg, {:viewport_event, event}}
  defp scroll_or_ignore(%Event.Key{key: :up}), do: {:msg, {:scroll, -1}}
  defp scroll_or_ignore(%Event.Key{key: :down}), do: {:msg, {:scroll, 1}}
  defp scroll_or_ignore(_), do: :ignore

  def update({:resize, w, h}, state) do
    vp = %{state.viewport | dimensions: {max(w, 10), max(h - 5, 3)}}
    %{state | dimensions: {w, h}, viewport: vp}
  end

  def update({:scroll, delta}, state) do
    %{state | viewport: scroll_viewport(state.viewport, delta)}
  end

  def update({:viewport_event, event}, state) do
    {vp, _} = Viewport.update(event, state.viewport)
    %{state | viewport: vp}
  end

  def update({:input_event, event}, state) do
    {input, messages} = TextInput.update(event, state.input)
    state = %{state | input: input}

    result =
      Enum.reduce(messages, state, fn
        {:submit, value}, acc -> submit(value, acc)
        {:changed, _}, acc -> acc
        _, acc -> acc
      end)

    cond do
      result == :quit -> {state, [Command.shutdown()]}
      is_map(result) -> result
      true -> result
    end
  end

  def update({:permission_answer, answer}, %{pending_permission: p} = state) when not is_nil(p) do
    decision =
      case answer do
        "y" -> :allow
        "yes" -> :allow
        "a" -> :allow
        "always" -> :allow
        _ -> {:deny, "denied by user"}
      end

    if answer in ["a", "always"], do: persist_permission(state.cwd, p.tool, "allow")
    send(p.from, {:permission_response, p.ref, decision})
    %{state | pending_permission: nil, status: "running...", diff_view: nil}
  end

  def update({:agent_result, {:ok, {:ok, _content, messages}}}, state) do
    state = %{
      state
      | busy: false,
        status: "ready",
        messages: messages,
        pending_permission: nil,
        partial: "",
        diff_view: nil
    }

    state = refresh_viewport(state)
    save_session(state)
    state
  end

  def update({:agent_result, {:ok, {:error, err}}}, state) do
    state = %{
      state
      | busy: false,
        status: "error",
        pending_permission: nil,
        partial: "",
        diff_view: nil,
        messages: state.messages ++ [%{role: "assistant", content: "Error: #{inspect(err)}"}]
    }

    state = refresh_viewport(state)
    save_session(state)
    state
  end

  def update({:agent_result, {:error, err}}, state) do
    state = %{
      state
      | busy: false,
        status: "error",
        pending_permission: nil,
        partial: "",
        diff_view: nil,
        messages: state.messages ++ [%{role: "assistant", content: "Error: #{inspect(err)}"}]
    }

    refresh_viewport(state)
  end

  def update(:quit, state), do: {state, [Command.shutdown()]}
  def update(_msg, state), do: state

  def handle_info({:permission_request, ref, from, tool, args}, state) do
    preview = permission_preview(tool, args, state.cwd)
    line = if preview == "", do: nil, else: %{kind: :tool, text: preview}
    tool_log = if line, do: (state.tool_log ++ [line]) |> Enum.take(-12), else: state.tool_log
    diff_view = build_diff_view(tool, args, state.cwd)

    state = %{
      state
      | pending_permission: %{ref: ref, from: from, tool: tool, args: args},
        status: "permission: #{tool}",
        tool_log: tool_log,
        diff_view: diff_view
    }

    {refresh_viewport(state), []}
  end

  def handle_info({:agent_event, %{type: :status, status: status}}, state) do
    {refresh_viewport(%{state | status: to_string(status)}), []}
  end

  def handle_info({:agent_event, %{type: :tool_start, name: name, args: args}}, state) do
    line = %{kind: :tool, text: "-> #{name} #{summarize(args, 100)}"}

    {refresh_viewport(%{
       state
       | status: "tool: #{name}",
         tool_log: (state.tool_log ++ [line]) |> Enum.take(-12)
     }), []}
  end

  def handle_info({:agent_event, %{type: :tool_result, name: name, result: result}}, state) do
    line = %{kind: :tool, text: "<- #{name} #{summarize(result, 100)}"}
    {refresh_viewport(%{state | tool_log: (state.tool_log ++ [line]) |> Enum.take(-12)}), []}
  end

  def handle_info(
        {:agent_event, %{type: :assistant_done, content: content, tool_calls: tcs}},
        state
      )
      when is_list(tcs) and tcs != [] do
    text =
      if is_binary(content) and String.trim(content) != "",
        do: summarize(content, 120),
        else: "(tool calls)"

    line = %{kind: :tool, text: "assistant: #{text}"}

    {refresh_viewport(%{
       state
       | status: "running tools...",
         tool_log: (state.tool_log ++ [line]) |> Enum.take(-12)
     }), []}
  end

  def handle_info({:agent_event, %{type: :assistant_delta, content: content}}, state)
      when is_binary(content) do
    {refresh_viewport(%{state | status: "responding...", partial: state.partial <> content}), []}
  end

  def handle_info({:agent_event, %{type: :completed}}, state) do
    {refresh_viewport(%{state | status: "ready", partial: ""}), []}
  end

  def handle_info(_msg, state), do: {state, []}

  def view(state) do
    {w, h} = state.dimensions
    header_h = 1
    input_h = 1
    footer_h = 1
    chat_h = max(h - header_h - input_h - footer_h - 2, 3)

    header = render_header(state, w)

    input_frame =
      if state.busy or not is_nil(state.pending_permission) do
        Frame.from_rows([[{"  ...", Style.new(fg: :bright_black)}]], w, 1)
      else
        TextInput.view(state.input, {max(w - 2, 10), 1})
      end

    footer = render_footer(state)

    {base_chat_h, diff_frame} =
      case state.diff_view do
        nil ->
          {chat_h, nil}

        dv ->
          dh = min(10, max(h - 8, 5))
          dv = DiffViewer.set_dimensions(dv, {max(w, 10), dh})
          {max(chat_h - dh, 3), DiffViewer.view(dv, {max(w, 10), dh})}
      end

    viewport =
      %{state.viewport | dimensions: {w, base_chat_h}}
      |> Viewport.set_content(chat_rows(state.messages, state.tool_log, w, state.partial))

    chat = Viewport.view(viewport, {w, base_chat_h})

    base = Frame.new(w, h)
    base = Frame.overlay(base, Frame.from_rows([header], w, 1), 1, 1)
    base = Frame.overlay(base, chat, 1, 2)
    base = if diff_frame, do: Frame.overlay(base, diff_frame, 1, base_chat_h + 2), else: base
    prompt_row = Frame.from_rows([[{"❯ ", Style.new(fg: :yellow, attrs: [:bold])}]], 2, 1)
    base = Frame.overlay(base, prompt_row, 1, h - 1)
    base = Frame.overlay(base, input_frame, 3, h - 1)
    Frame.overlay(base, Frame.from_rows([footer], w, 1), 1, h)
  end

  defp submit(value, state) do
    prompt = String.trim(value)

    cond do
      prompt == "" ->
        state

      String.starts_with?(prompt, "/") ->
        run_tui_command(prompt, state)

      true ->
        run_prompt(prompt, state)
    end
  end

  defp run_prompt(prompt, state) do
    messages = state.messages ++ [%{role: "user", content: prompt}]
    app = self()

    ctx = %{
      cwd: state.cwd,
      config: state.config,
      mode: state.mode,
      model: state.model,
      provider: state.provider,
      app: app
    }

    cmd =
      Command.async(fn -> run_agent(messages, ctx) end, fn result -> {:agent_result, result} end)

    state = %{
      state
      | input: TextInput.init(placeholder: "Ask Scott..."),
        messages: messages,
        busy: true,
        status: "thinking...",
        tool_log: [],
        partial: ""
    }

    {refresh_viewport(state), [cmd]}
  end

  defp run_tui_command("/exit" <> _, _state), do: :quit

  defp run_tui_command("/quit" <> _, _state), do: :quit

  defp run_tui_command("/clear" <> _, state) do
    %{state | messages: [], tool_log: [], status: "ready", diff_view: nil}
  end

  defp run_tui_command("/help" <> _, state) do
    msg = [
      %{
        role: "assistant",
        content:
          "Commands: /exit /clear /sessions /resume last|ID /mode plan|build /provider NAME /model NAME /help"
      }
    ]

    %{state | messages: state.messages ++ msg, status: "ready"}
  end

  defp run_tui_command("/sessions" <> _, state) do
    sessions =
      case Scott.Session.StoreJSON.resolve().list(state.cwd) do
        [] ->
          "No saved sessions."

        list ->
          Enum.map_join(list, "\n", fn s ->
            id = s["id"] || s[:id] || "?"
            updated = s["updated_at"] || s[:updated_at] || ""
            "  #{id}  #{updated}"
          end)
      end

    msg = [%{role: "assistant", content: "Sessions:\n#{sessions}"}]
    %{state | messages: state.messages ++ msg, status: "ready"}
  end

  defp run_tui_command("/resume " <> rest, state) do
    id = String.trim(rest)
    id = if id == "last", do: "last", else: id

    messages =
      case load_resume(state.cwd, id) do
        [] -> []
        msgs -> msgs
      end

    %{
      state
      | session_id: if(id == "last", do: state.session_id, else: id),
        messages: messages,
        status: "ready",
        diff_view: nil
    }
  end

  defp run_tui_command("/mode " <> rest, state) do
    mode = String.trim(rest)

    cond do
      mode not in ["plan", "build"] ->
        msg = [%{role: "assistant", content: "Invalid mode. Use: plan | build"}]
        %{state | messages: state.messages ++ msg}

      true ->
        %{state | mode: mode, status: "mode=#{mode}"}
    end
  end

  defp run_tui_command("/provider " <> rest, state) do
    provider = String.trim(rest)

    cond do
      provider not in ["openai", "anthropic"] ->
        msg = [%{role: "assistant", content: "Invalid provider. Use: openai | anthropic"}]
        %{state | messages: state.messages ++ msg}

      true ->
        %{state | provider: provider, status: "provider=#{provider}"}
    end
  end

  defp run_tui_command("/model " <> rest, state) do
    model = String.trim(rest)
    %{state | model: model, status: "model=#{model}"}
  end

  defp run_tui_command(_cmd, state) do
    msg = [%{role: "assistant", content: "Unknown command. Type /help for available commands."}]
    %{state | messages: state.messages ++ msg, status: "ready"}
  end

  defp refresh_viewport(state) do
    {w, h} = state.dimensions
    chat_h = max(h - 5, 3)

    vp =
      %{state.viewport | dimensions: {w, chat_h}}
      |> Viewport.set_content(chat_rows(state.messages, state.tool_log, w, state.partial))

    %{state | viewport: vp}
  end

  defp render_header(state, _w) do
    [
      {"Scott", Style.new(fg: :cyan, attrs: [:bold])},
      {"  #{state.provider}/#{state.model}  mode=#{state.mode}  #{state.status}",
       Style.new(fg: :bright_black)}
    ]
  end

  defp render_footer(state) do
    text =
      case state.pending_permission do
        nil -> "Esc quit  Enter send  PgUp/PgDn scroll  session=#{state.session_id}"
        p -> "PERMISSION #{p.tool}: #{summarize(inspect(p.args), 40)}  [y]es [n]o [a]lways"
      end

    style =
      if state.pending_permission,
        do: Style.new(fg: :yellow, attrs: [:bold]),
        else: Style.new(fg: :bright_black)

    [{text, style}]
  end

  defp chat_rows(messages, tool_log, w, partial \\ "") do
    msg_rows = Enum.flat_map(messages, &message_rows(&1, w))

    tool_rows =
      case tool_log do
        [] ->
          []

        _ ->
          [
            [{"--- tools ---", Style.new(fg: :bright_black)}]
            | Enum.map(tool_log, fn l -> [{l.text, Style.new(fg: :yellow)}] end)
          ]
      end

    partial_rows =
      if is_binary(partial) and partial != "",
        do: block_rows("scott", partial, Style.new(fg: :cyan, attrs: [:bold]), w),
        else: []

    rows = msg_rows ++ tool_rows ++ partial_rows

    if rows == [],
      do: [[{"No messages yet. Type a prompt and press Enter.", Style.new(fg: :bright_black)}]],
      else: rows
  end

  defp message_rows(%{role: "user", content: content}, w),
    do: block_rows("you", content, Style.new(fg: :green, attrs: [:bold]), w)

  defp message_rows(%{role: "assistant", content: content}, w),
    do: block_rows("scott", content, Style.new(fg: :cyan, attrs: [:bold]), w)

  defp message_rows(%{"role" => role, "content" => content}, w),
    do: message_rows(%{role: role, content: content}, w)

  defp message_rows(_, _), do: []

  defp block_rows(label, content, label_style, w) do
    parts = split_code_blocks(content || "")

    Enum.flat_map(parts, fn
      {:text, text} ->
        text_rows(label, text, label_style, w)

      {:code, lang, code} ->
        code_rows(lang, code, w)
    end) ++ [[""]]
  end

  defp split_code_blocks(content) do
    parts = String.split(content, "```")

    parts
    |> Enum.with_index()
    |> Enum.map(fn {part, index} ->
      if rem(index, 2) == 0, do: {:text, part, nil}, else: {:code, "", part}
    end)
    |> Enum.reject(fn
      {:text, "", nil} -> true
      _ -> false
    end)
  end

  defp text_rows(label, text, label_style, w) do
    lines = String.split(text, "\n") |> Enum.take(60)
    lines = if lines == [], do: [""], else: lines
    [first | rest] = lines

    header = [
      {label <> "> ", label_style},
      {truncate(first, max(w - String.length(label) - 4, 10)), Style.new(fg: :white)}
    ]

    rest_rows =
      Enum.map(rest, fn line ->
        [{"  " <> truncate(line, max(w - 4, 10)), Style.new(fg: :white)}]
      end)

    [header | rest_rows]
  end

  defp code_rows(lang, code, w) do
    lines = String.split(code, "\n") |> Enum.take(40)
    lines = if lines == [], do: [""], else: lines

    header = [
      {"  ▼ code", Style.new(fg: :magenta, attrs: [:bold])},
      {truncate(lang, max(w - 10, 5)), Style.new(fg: :bright_black)}
    ]

    code_rows_ =
      Enum.map(lines, fn line ->
        [{"  │ " <> truncate(line, max(w - 6, 5)), Style.new(fg: :magenta)}]
      end)

    footer = [{"  └─", Style.new(fg: :magenta, attrs: [:bold])}]

    [header | code_rows_] ++ [footer]
  end

  defp run_agent(messages, ctx) do
    internal = Enum.map(messages, fn m -> %{role: m.role, content: m.content} end)

    approver = fn tool, args ->
      case Scott.Config.permission(ctx.config, tool) do
        "allow" ->
          :allow

        "deny" ->
          {:deny, "denied by config"}

        _ ->
          ref = make_ref()
          send(ctx.app, {:permission_request, ref, self(), tool, args})

          receive do
            {:permission_response, ^ref, decision} -> decision
          after
            300_000 -> {:deny, "permission timeout"}
          end
      end
    end

    case Scott.Agent.Loop.run(internal,
           config: ctx.config,
           cwd: ctx.cwd,
           mode: ctx.mode,
           model: ctx.model,
           provider: ctx.provider,
           approver: approver,
           on_event: fn event -> send(ctx.app, {:agent_event, event}) end
         ) do
      {:ok, new_messages, resp} ->
        visible =
          new_messages
          |> Enum.reject(fn m -> (m[:role] || m["role"]) == "system" end)
          |> Enum.filter(fn m -> (m[:role] || m["role"]) in ["user", "assistant"] end)
          |> Enum.map(fn m ->
            %{role: m[:role] || m["role"], content: m[:content] || m["content"] || ""}
          end)

        {:ok, resp.content || "", visible}

      {:error, err} ->
        {:error, err}
    end
  end

  defp save_session(state) do
    meta = %{
      "id" => state.session_id,
      "cwd" => state.cwd,
      "mode" => state.mode,
      "model" => state.model,
      "provider" => state.provider,
      "updated_at" => DateTime.utc_now() |> DateTime.to_iso8601()
    }

    messages = Enum.map(state.messages, fn m -> %{"role" => m.role, "content" => m.content} end)
    Scott.Session.StoreJSON.resolve().save(state.cwd, state.session_id, meta, messages)
  rescue
    _ -> :ok
  end

  defp load_resume(_cwd, nil), do: []

  defp load_resume(cwd, "last") do
    case Scott.Session.StoreJSON.resolve().list(cwd) do
      [%{"id" => id} | _] -> load_resume(cwd, id)
      _ -> []
    end
  end

  defp load_resume(cwd, id) do
    case Scott.Session.StoreJSON.resolve().load(cwd, id) do
      {:ok, %{messages: messages}} ->
        Enum.map(messages, fn m -> %{role: m["role"] || "user", content: m["content"] || ""} end)
        |> Enum.filter(fn m -> m.role in ["user", "assistant"] end)

      _ ->
        []
    end
  end

  defp persist_permission(cwd, tool, value) do
    path = Path.join([cwd, ".scott", "config.json"])

    existing =
      case File.read(path) do
        {:ok, data} ->
          case JSON.decode(data) do
            {:ok, m} when is_map(m) -> m
            _ -> %{}
          end

        _ ->
          %{}
      end

    perms = Map.get(existing, "permissions") || %{}
    existing = Map.put(existing, "permissions", Map.put(perms, tool, value))
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, JSON.encode!(existing))
  rescue
    _ -> :ok
  end

  defp scroll_viewport(vp, delta) do
    key = if delta < 0, do: :up, else: :down
    steps = min(abs(delta), 50)

    Enum.reduce(1..max(steps, 1), vp, fn _, acc ->
      {acc2, _} = Viewport.update(%Event.Key{key: key}, acc)
      acc2
    end)
  end

  defp build_diff_view("edit_file", args, cwd) do
    path = Path.expand(args["path"] || "", cwd)

    old =
      case File.read(path) do
        {:ok, c} -> c
        _ -> ""
      end

    new =
      if String.contains?(old, args["old_string"] || ""),
        do: String.replace(old, args["old_string"] || "", args["new_string"] || ""),
        else: old

    DiffViewer.init(
      before: old,
      after: new,
      old_label: "before",
      new_label: "after",
      mode: :unified
    )
  rescue
    _ -> nil
  end

  defp build_diff_view("write_file", args, cwd) do
    path = Path.expand(args["path"] || "", cwd)

    old =
      case File.read(path) do
        {:ok, c} -> c
        _ -> ""
      end

    DiffViewer.init(
      before: old,
      after: args["content"] || "",
      old_label: "before",
      new_label: "after",
      mode: :unified
    )
  rescue
    _ -> nil
  end

  defp build_diff_view(_, _, _), do: nil

  defp permission_preview("edit_file", args, cwd) do
    path = Path.expand(args["path"] || "", cwd)
    diff = Scott.Tools.Diff.preview_edit(path, args["old_string"] || "", args["new_string"] || "")
    "diff: " <> summarize(diff, 300)
  end

  defp permission_preview("write_file", args, cwd) do
    path = Path.expand(args["path"] || "", cwd)
    diff = Scott.Tools.Diff.preview_write(path, args["content"] || "")
    "diff: " <> summarize(diff, 300)
  end

  defp permission_preview("bash", args, _cwd), do: "$ " <> summarize(args["command"] || "", 200)
  defp permission_preview(_, _, _), do: ""

  defp summarize(value, max) when is_binary(value) do
    value |> String.replace("\n", " ") |> String.slice(0, max)
  end

  defp summarize(value, max), do: value |> inspect() |> summarize(max)

  defp truncate(text, max) when is_binary(text) do
    text = String.replace(text, "\t", "  ")
    if String.length(text) > max, do: String.slice(text, 0, max) <> "...", else: text
  end

  defp truncate(_, _), do: ""
end
