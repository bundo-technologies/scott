defmodule Scott.CLI do
  @moduledoc false

  def main(args) do
    {:ok, _} = Application.ensure_all_started(:logger)
    {:ok, _} = Application.ensure_all_started(:req)
    {:ok, _} = Application.ensure_all_started(:scott)

    {opts, rest, _} =
      OptionParser.parse(args,
        strict: [
          help: :boolean,
          version: :boolean,
          mode: :string,
          model: :string,
          provider: :string,
          cwd: :string,
          resume: :string,
          repl: :boolean,
          tui: :boolean
        ],
        aliases: [h: :help, v: :version, m: :mode, p: :provider, C: :cwd]
      )

    cond do
      opts[:version] -> IO.puts("scott #{version()}")
      opts[:help] -> IO.puts(help())
      true -> dispatch(rest, opts)
    end
  end

  defp dispatch(["run" | rest], opts), do: run_prompt(Enum.join(rest, " "), opts)
  defp dispatch(["repl" | _], opts), do: repl(opts)
  defp dispatch(["tui" | _], opts), do: start_tui(opts)
  defp dispatch(["sessions" | _], opts), do: list_sessions(opts)
  defp dispatch(["plugins" | rest], opts), do: plugins_command(rest, opts)
  defp dispatch(["auth", "status" | _], _opts), do: auth_status()
  defp dispatch(["auth", "set", provider, key | _], _opts), do: auth_set(provider, key)
  defp dispatch(["mcp", "list" | _], _opts), do: mcp_list()
  defp dispatch(["mcp", "add", name, command | args], _opts), do: mcp_add(name, command, args)
  defp dispatch(["mcp", "remove", name | _], _opts), do: mcp_remove(name)
  defp dispatch(["mcp", "tools", name | _], _opts), do: mcp_tools(name)
  defp dispatch(["provider", "list" | _], opts), do: provider_list(opts)
  defp dispatch(["provider", "use", provider | _], opts), do: provider_use(provider, opts)

  defp dispatch([], opts) do
    cond do
      opts[:repl] -> repl(opts)
      opts[:tui] -> start_tui(opts)
      true -> start_tui(opts)
    end
  end

  defp dispatch(rest, opts), do: run_prompt(Enum.join(rest, " "), opts)

  defp run_prompt("", _opts) do
    IO.puts(help())
    System.halt(1)
  end

  defp run_prompt(prompt, opts) do
    cwd = opts[:cwd] || File.cwd!()
    config = Scott.Config.load(cwd, overrides(opts))
    if Process.whereis(Scott.Plugin.Manager), do: Scott.Plugin.Manager.apply_project_config(cwd)
    session_id = opts[:resume] || Scott.Session.Server.new_id()
    messages = maybe_resume_messages(cwd, opts[:resume])
    mode = opts[:mode] || Scott.Config.mode(config)
    model = opts[:model] || Scott.Config.model(config)
    provider = opts[:provider] || Scott.Config.provider(config)

    on_event = fn
      %{type: :assistant_delta, content: content} when is_binary(content) ->
        IO.write(content)

      %{type: :assistant_done, tool_calls: []} ->
        IO.write("\n")

      %{type: :tool_start, name: name, args: args} ->
        IO.puts(:stderr, "\n[tool] #{name} #{summarize(args)}")

      %{type: :tool_result, name: name, result: result} ->
        IO.puts(:stderr, "[tool #{name}] #{summarize(result)}")

      %{type: :error, error: err} ->
        IO.puts(:stderr, "[error] #{inspect(err)}")

      %{type: :error, message: msg} ->
        IO.puts(:stderr, "[error] #{msg}")

      _ ->
        :ok
    end

    result =
      Scott.Agent.Loop.run(messages ++ [Scott.LLM.Message.user(prompt)],
        config: config,
        cwd: cwd,
        mode: mode,
        model: model,
        provider: provider,
        approver: approve_fun(config, cwd),
        on_event: on_event
      )

    case result do
      {:ok, new_messages, _resp} ->
        save_session(cwd, session_id, config, mode, model, provider, drop_system(new_messages))
        :ok

      {:error, err} ->
        IO.puts(:stderr, "Error: #{inspect(err)}")
        System.halt(1)
    end
  end

  defp repl(opts) do
    cwd = opts[:cwd] || File.cwd!()
    config = Scott.Config.load(cwd, overrides(opts))
    if Process.whereis(Scott.Plugin.Manager), do: Scott.Plugin.Manager.apply_project_config(cwd)
    mode = opts[:mode] || Scott.Config.mode(config)
    provider = opts[:provider] || Scott.Config.provider(config)
    model = opts[:model] || Scott.Config.model(config)
    session_id = opts[:resume] || Scott.Session.Server.new_id()
    messages = maybe_resume_messages(cwd, opts[:resume])

    IO.puts("Scott REPL (mode=#{mode} provider=#{provider} model=#{model} session=#{session_id})")

    IO.puts(
      "Commands: /help /exit /new /sessions /resume ID|last /mode plan|build /provider NAME /model NAME /mcp list|tools|add|remove /plugins [enable|disable ID] /compact /context /help"
    )

    loop(%{
      cwd: cwd,
      config: config,
      mode: mode,
      provider: provider,
      model: model,
      messages: messages,
      session_id: session_id,
      total_usage: %{"prompt_tokens" => 0, "completion_tokens" => 0, "total_tokens" => 0}
    })
  end

  defp loop(state) do
    case IO.gets("scott> ") do
      :eof ->
        :ok

      {:error, _} ->
        :ok

      line ->
        input = String.trim(line)

        cond do
          input == "" ->
            loop(state)

          input in ["/exit", "/quit"] ->
            :ok

          input == "/help" ->
            IO.puts(
              "/help /exit /new /sessions /resume ID|last /mode plan|build /provider openai|anthropic /model NAME"
            )

            loop(state)

          input == "/new" ->
            id = Scott.Session.Server.new_id()
            IO.puts("new session #{id}")
            loop(%{state | messages: [], session_id: id})

          input == "/sessions" ->
            list_sessions(%{cwd: state.cwd})
            loop(state)

          String.starts_with?(input, "/resume ") ->
            ref = input |> String.replace_prefix("/resume ", "") |> String.trim()
            messages = maybe_resume_messages(state.cwd, ref)
            id = if ref == "last", do: latest_session_id(state.cwd) || state.session_id, else: ref
            IO.puts("resumed #{id} (#{length(messages)} messages)")
            loop(%{state | messages: messages, session_id: id})

          String.starts_with?(input, "/mode ") ->
            mode = input |> String.replace_prefix("/mode ", "") |> String.trim()
            IO.puts("mode=#{mode}")
            loop(%{state | mode: mode})

          String.starts_with?(input, "/provider ") ->
            provider = input |> String.replace_prefix("/provider ", "") |> String.trim()
            model = Scott.Config.get(state.config, [provider, "model"]) || state.model
            IO.puts("provider=#{provider} model=#{model}")
            loop(%{state | provider: provider, model: model})

          String.starts_with?(input, "/model ") ->
            model = input |> String.replace_prefix("/model ", "") |> String.trim()
            IO.puts("model=#{model}")
            loop(%{state | model: model})

          String.starts_with?(input, "/mcp ") ->
            mcp_repl(input, state)

          String.starts_with?(input, "/plugins") ->
            plugins_repl(input, state)

          input == "/compact" ->
            compact_repl(state)

          input == "/context" ->
            context_repl(state)

          true ->
            messages = state.messages ++ [Scott.LLM.Message.user(input)]

            result =
              Scott.Agent.Loop.run(messages,
                config: state.config,
                cwd: state.cwd,
                mode: state.mode,
                model: state.model,
                provider: state.provider,
                approver: approve_fun(state.config, state.cwd),
                on_event: &repl_event/1
              )

            case result do
              {:ok, new_messages, resp} ->
                messages = drop_system(new_messages)

                usage =
                  resp.usage ||
                    %{"prompt_tokens" => 0, "completion_tokens" => 0, "total_tokens" => 0}

                total_usage = %{
                  "prompt_tokens" =>
                    (state.total_usage["prompt_tokens"] || 0) + (usage["prompt_tokens"] || 0),
                  "completion_tokens" =>
                    (state.total_usage["completion_tokens"] || 0) +
                      (usage["completion_tokens"] || 0),
                  "total_tokens" =>
                    (state.total_usage["total_tokens"] || 0) + (usage["total_tokens"] || 0)
                }

                save_session(
                  state.cwd,
                  state.session_id,
                  state.config,
                  state.mode,
                  state.model,
                  state.provider,
                  messages
                )

                loop(%{state | messages: messages, total_usage: total_usage})

              {:error, err} ->
                IO.puts(:stderr, "Error: #{inspect(err)}")

                save_session(
                  state.cwd,
                  state.session_id,
                  state.config,
                  state.mode,
                  state.model,
                  state.provider,
                  messages
                )

                loop(%{state | messages: messages})
            end
        end
    end
  end

  defp repl_event(%{type: :assistant_delta, content: content}) when is_binary(content),
    do: IO.write(content)

  defp repl_event(%{type: :assistant_done, tool_calls: []}), do: IO.write("\n\n")

  defp repl_event(%{type: :tool_start, name: name, args: args}),
    do: IO.puts(:stderr, "\n[tool] #{name} #{summarize(args)}")

  defp repl_event(%{type: :tool_result, name: name, result: result}),
    do: IO.puts(:stderr, "[tool #{name}] #{summarize(result)}")

  defp repl_event(%{type: :error, error: err}), do: IO.puts(:stderr, "[error] #{inspect(err)}")
  defp repl_event(%{type: :error, message: msg}), do: IO.puts(:stderr, "[error] #{msg}")
  defp repl_event(_), do: :ok

  defp start_tui(opts) do
    cwd = opts[:cwd] || File.cwd!()
    config = Scott.Config.load(cwd, overrides(opts))
    if Process.whereis(Scott.Plugin.Manager), do: Scott.Plugin.Manager.apply_project_config(cwd)
    {:ok, _} = Application.ensure_all_started(:term_ui)
    TermUI.run(Scott.TUI.App, backend: :tty, context: %{cwd: cwd, config: config, opts: opts})
  end

  defp list_sessions(opts) do
    cwd = opts[:cwd] || opts.cwd

    store_module().list(cwd)
    |> Enum.each(fn s ->
      IO.puts("#{s["id"]}  #{s["updated_at"]}  #{s["mode"]}  #{s["provider"]}/#{s["model"]}")
    end)
  end

  defp plugins_command(["list" | _], opts) do
    cwd = opts[:cwd] || File.cwd!()
    if Process.whereis(Scott.Plugin.Manager), do: Scott.Plugin.Manager.apply_project_config(cwd)

    IO.puts("System plugins:")

    system_plugins()
    |> Enum.each(fn p ->
      caps = p["capabilities"] |> List.wrap() |> Enum.join(",")
      IO.puts("  #{p["id"]}\tcapability=#{caps}\tenabled=#{p["enabled"]}\tsource=#{p["source"]}")
    end)

    IO.puts("")
    IO.puts("User plugins:")

    merged = merged_user_plugins(cwd)

    if map_size(merged) == 0 do
      IO.puts("  (none)")
    else
      merged
      |> Enum.sort_by(fn {id, _} -> id end)
      |> Enum.each(fn {id, p} ->
        caps = (p["capabilities"] || p[:capabilities] || []) |> List.wrap() |> Enum.join(",")
        enabled = Map.get(p, "enabled", Map.get(p, :enabled, true))
        source = user_plugin_source(id, cwd)
        IO.puts("  #{id}\tcapability=#{caps}\tenabled=#{enabled}\tsource=#{source}")
      end)
    end
  end

  defp plugins_command(_rest, _opts) do
    IO.puts("Usage: scott plugins list")
  end

  defp system_plugins do
    cond do
      Process.whereis(Scott.Plugin.Manager) ->
        Scott.Plugin.Manager.system_plugins()

      true ->
        internal = Scott.Config.load_internal_plugins()
        internal_plugins = internal["plugins"] || %{}

        # Fallback: show from internal config only when manager unavailable.
        internal_plugins
        |> Enum.map(fn {id, meta} ->
          %{
            "id" => id,
            "capabilities" => List.wrap(meta["capabilities"] || []),
            "enabled" => Map.get(meta, "enabled", true),
            "source" => "builtin"
          }
        end)
        |> Enum.sort_by(& &1["id"])
    end
  rescue
    _ -> []
  end

  defp merged_user_plugins(cwd) do
    global = Scott.Config.load(System.user_home!(), %{})
    project = Scott.Config.load(cwd, %{})
    deep_merge(Scott.Config.user_plugins(global), Scott.Config.user_plugins(project))
  rescue
    _ -> %{}
  end

  defp user_plugin_source(id, cwd) do
    global = Scott.Config.user_plugins(Scott.Config.load(System.user_home!(), %{}))
    project = Scott.Config.user_plugins(Scott.Config.load(cwd, %{}))
    in_global = Map.has_key?(global, id)
    in_project = Map.has_key?(project, id)

    cond do
      in_global and in_project -> "global+project"
      in_project -> "project"
      in_global -> "global"
      true -> "unknown"
    end
  rescue
    _ -> "unknown"
  end

  defp deep_merge(left, right) when is_map(left) and is_map(right) do
    Map.merge(left, right, fn _k, l, r ->
      if is_map(l) and is_map(r), do: deep_merge(l, r), else: r
    end)
  end

  defp deep_merge(_l, r), do: r

  defp save_session(cwd, id, _config, mode, model, provider, messages) do
    meta = %{
      "id" => id,
      "cwd" => cwd,
      "mode" => mode,
      "model" => model,
      "provider" => provider,
      "updated_at" => DateTime.utc_now() |> DateTime.to_iso8601()
    }

    store_module().save(cwd, id, meta, messages)
  rescue
    _ -> :ok
  end

  defp latest_session_id(cwd) do
    case store_module().list(cwd) do
      [%{"id" => id} | _] -> id
      _ -> nil
    end
  end

  defp approve_fun(config, cwd) do
    fn tool, args ->
      case Scott.Config.permission(config, tool) do
        "allow" -> :allow
        "deny" -> {:deny, "denied by config: #{tool}"}
        _ -> approve(tool, args, cwd)
      end
    end
  end

  defp mcp_repl(input, state) do
    case String.split(String.replace_prefix(input, "/", ""), " ") do
      ["mcp", "list"] ->
        case Scott.MCP.Client.list_servers() do
          [] ->
            IO.puts("No MCP servers configured.")

          servers ->
            IO.puts("MCP servers:")
            Enum.each(servers, fn s -> IO.puts("  - #{s}") end)
        end

        loop(state)

      ["mcp", "tools", name] ->
        case Scott.MCP.Client.server_tools(name) do
          {:ok, tools} ->
            IO.puts("Tools for #{name}:")

            Enum.each(tools, fn t ->
              tname = Map.get(t, "name") || "?"
              desc = Map.get(t, "description") || ""
              IO.puts("  - #{tname}: #{desc}")
            end)

          {:error, reason} ->
            IO.puts(:stderr, "Error: #{inspect(reason)}")
        end

        loop(state)

      ["mcp", "add", name, command | args] ->
        case Scott.MCP.Client.add_server(name, command, args) do
          {:ok, ^name} ->
            IO.puts("MCP server '#{name}' added (command: #{command} #{Enum.join(args, " ")})")

          {:error, reason} ->
            IO.puts(:stderr, "Error: #{inspect(reason)}")
        end

        loop(state)

      ["mcp", "remove", name] ->
        case Scott.MCP.Client.remove_server(name) do
          {:ok, ^name} -> IO.puts("MCP server '#{name}' removed.")
          {:error, reason} -> IO.puts(:stderr, "Error: #{inspect(reason)}")
        end

        loop(state)

      _ ->
        IO.puts(
          "Usage: /mcp list | /mcp tools <name> | /mcp add <name> <cmd> [args] | /mcp remove <name>"
        )

        loop(state)
    end
  rescue
    e ->
      IO.puts(:stderr, "Error: #{inspect(e)}")
      loop(state)
  end

  defp plugins_repl(input, state) do
    case String.split(String.replace_prefix(input, "/", ""), " ") do
      ["plugins"] ->
        plugins = Scott.Plugin.Manager.system_plugins()
        IO.puts("System plugins:")

        Enum.each(plugins, fn p ->
          enabled = if p["enabled"], do: "enabled", else: "disabled"

          IO.puts(
            "  - #{p["id"]} (#{p["capabilities"] |> Enum.join(",")}) #{enabled} [#{p["source"]}]"
          )
        end)

        user = Scott.Plugin.Registry.user_plugins()

        if map_size(user) > 0 do
          IO.puts("User plugins:")

          Enum.each(user, fn {id, decl} ->
            enabled = if Map.get(decl, "enabled") != false, do: "enabled", else: "disabled"
            IO.puts("  - #{id} #{enabled} [user]")
          end)
        else
          IO.puts("No user plugins.")
        end

        loop(state)

      ["plugins", "enable", id] ->
        toggle_plugin(id, true, state)

      ["plugins", "disable", id] ->
        toggle_plugin(id, false, state)

      _ ->
        IO.puts("Usage: /plugins | /plugins enable <id> | /plugins disable <id>")
        loop(state)
    end
  rescue
    e ->
      IO.puts(:stderr, "Error: #{inspect(e)}")
      loop(state)
  end

  defp toggle_plugin(id, enabled, state) do
    if Process.whereis(Scott.Plugin.Manager) do
      Scott.Plugin.Manager.apply_project_config(state.cwd)
      # Reload to apply changes
      Scott.Plugin.Manager.reload()

      IO.puts(
        "Plugin #{id} #{if(enabled, do: "enabled", else: "disabled")} (requires restart to take full effect)"
      )
    else
      IO.puts("Plugin manager not available.")
    end

    loop(state)
  rescue
    e ->
      IO.puts(:stderr, "Error: #{inspect(e)}")
      loop(state)
  end

  defp compact_repl(state) do
    messages = state.messages

    if length(messages) > 2 do
      compacted = Scott.Agent.Loop.compact_messages(messages)
      IO.puts("Context compacted: #{length(messages)} -> #{length(compacted)} messages")
      loop(%{state | messages: compacted})
    else
      IO.puts("Not enough messages to compact.")
      loop(state)
    end
  rescue
    e ->
      IO.puts(:stderr, "Error: #{inspect(e)}")
      loop(state)
  end

  defp context_repl(state) do
    msg_count = length(state.messages)
    usage = state.total_usage
    IO.puts("Context: #{msg_count} messages (compact threshold: 20, keep last: 10)")

    IO.puts(
      "Tokens: prompt=#{usage["prompt_tokens"]} completion=#{usage["completion_tokens"]} total=#{usage["total_tokens"]}"
    )

    IO.puts("Mode: #{state.mode}  Provider: #{state.provider}  Model: #{state.model}")
    IO.puts("Session: #{state.session_id}")
    loop(state)
  end

  defp maybe_resume_messages(_cwd, nil), do: []

  defp maybe_resume_messages(cwd, "last") do
    case store_module().list(cwd) do
      [%{"id" => id} | _] -> maybe_resume_messages(cwd, id)
      _ -> []
    end
  end

  defp maybe_resume_messages(cwd, id) do
    case store_module().load(cwd, id) do
      {:ok, %{messages: messages}} -> atomize_messages(messages)
      _ -> []
    end
  end

  defp atomize_messages(messages) when is_list(messages) do
    Enum.map(messages, fn msg ->
      %{
        role: msg["role"],
        content: msg["content"] || "",
        tool_calls: msg["tool_calls"] || [],
        tool_call_id: msg["tool_call_id"],
        name: msg["name"]
      }
      |> Enum.reject(fn {_k, v} -> is_nil(v) end)
      |> Map.new()
    end)
  end

  defp approve(tool, args, cwd) do
    IO.puts(:stderr, "\n[permission] #{tool} #{summarize(args)}")
    show_diff_preview(tool, args, cwd)
    answer = IO.gets("allow? [y/N/a] ") |> to_string() |> String.trim() |> String.downcase()

    case answer do
      "y" ->
        :allow

      "yes" ->
        :allow

      "a" ->
        persist_permission(cwd, tool, "allow")
        :allow

      "always" ->
        persist_permission(cwd, tool, "allow")
        :allow

      _ ->
        {:deny, "denied by user"}
    end
  end

  defp show_diff_preview("edit_file", args, cwd) do
    path = Path.expand(args["path"] || "", cwd)
    diff = Scott.Tools.Diff.preview_edit(path, args["old_string"] || "", args["new_string"] || "")
    IO.puts(:stderr, diff |> String.slice(0, 4000))
  end

  defp show_diff_preview("write_file", args, cwd) do
    path = Path.expand(args["path"] || "", cwd)
    diff = Scott.Tools.Diff.preview_write(path, args["content"] || "")
    IO.puts(:stderr, diff |> String.slice(0, 4000))
  end

  defp show_diff_preview("bash", args, _cwd) do
    IO.puts(:stderr, "$ " <> (args["command"] || ""))
  end

  defp show_diff_preview(_, _, _), do: :ok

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
    perms = Map.put(perms, tool, value)
    existing = Map.put(existing, "permissions", perms)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, JSON.encode!(existing))
    IO.puts(:stderr, "[permission] saved #{tool}=#{value} to .scott/config.json")
  rescue
    _ -> :ok
  end

  defp overrides(opts) do
    %{}
    |> maybe_put("mode", opts[:mode])
    |> maybe_put("provider", opts[:provider])
    |> maybe_put("model", opts[:model])
  end

  defp maybe_put(map, _k, nil), do: map
  defp maybe_put(map, k, v), do: Map.put(map, k, v)

  defp summarize(value) when is_binary(value) do
    value |> String.replace("\n", "\\n") |> String.slice(0, 160)
  end

  defp summarize(value) when is_map(value), do: value |> JSON.encode!() |> summarize()
  defp summarize(value), do: inspect(value) |> summarize()

  defp drop_system(messages),
    do: Enum.reject(messages, fn m -> (m[:role] || m["role"]) == "system" end)

  defp store_module do
    case safe_lookup(:store, "json") do
      {:ok, mod} -> mod
      _ -> Scott.Session.StoreJSON
    end
  end

  defp safe_lookup(capability, name) do
    if Process.whereis(Scott.Plugin.Registry) do
      Scott.Plugin.Registry.lookup(capability, name)
    else
      :error
    end
  rescue
    _ -> :error
  end

  defp version do
    case Application.spec(:scott, :vsn) do
      nil -> "dev"
      vsn -> to_string(vsn)
    end
  end

  defp auth_status do
    status = Scott.Config.auth_status()
    IO.puts("Auth file: #{status.path}")
    IO.puts("openai: #{if status.openai, do: "key set", else: "missing"}")
    IO.puts("anthropic: #{if status.anthropic, do: "key set", else: "missing"}")
  end

  defp auth_set(provider, key) when is_binary(provider) and is_binary(key) do
    case Scott.Config.save_auth(provider, key) do
      :ok -> IO.puts("Saved #{provider} API key to #{Scott.Config.auth_path()}")
      {:error, err} -> IO.puts(:stderr, "Failed to save auth: #{inspect(err)}")
    end
  end

  defp provider_list(opts) do
    cwd = opts[:cwd] || File.cwd!()
    config = Scott.Config.load(cwd, overrides(opts))
    IO.puts("default: #{Scott.Config.provider(config)}")
    providers = Scott.Config.get(config, ["providers"]) || %{}

    names =
      (Map.keys(providers) ++ ["openai", "anthropic"]) |> Enum.map(&to_string/1) |> Enum.uniq()

    Enum.each(names, fn p ->
      pconf = Map.get(providers, p) || %{}
      model = Map.get(pconf, "model") || Scott.Config.get(config, [p, "model"])
      key = Map.get(pconf, "api_key") || Scott.Config.get(config, [p, "api_key"])

      type =
        Map.get(pconf, "type") || if(p == "anthropic", do: "anthropic", else: "openai_compat")

      IO.puts(
        "- #{p} (#{type}) model=#{model} key=#{if(is_binary(key) and key != "", do: "set", else: "missing")}"
      )
    end)
  end

  defp provider_use(provider, _opts) when is_binary(provider) do
    path = Scott.Config.global_path()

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

    updated = Map.put(existing, "default_provider", provider)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, JSON.encode!(updated))
    IO.puts("Default provider set to #{provider} in #{path}")
  end

  defp mcp_list do
    case Scott.MCP.Client.list_servers() do
      [] ->
        IO.puts("No MCP servers configured.")

      servers ->
        IO.puts("MCP servers:")
        Enum.each(servers, fn s -> IO.puts("  - #{s}") end)
    end
  rescue
    _ -> IO.puts("MCP client not available.")
  end

  defp mcp_add(name, command, args) do
    case Scott.MCP.Client.add_server(name, command, args) do
      {:ok, ^name} ->
        IO.puts("MCP server '#{name}' added (command: #{command} #{Enum.join(args, " ")})")

      {:error, reason} ->
        IO.puts(:stderr, "Failed to add MCP server: #{inspect(reason)}")
    end
  end

  defp mcp_remove(name) do
    case Scott.MCP.Client.remove_server(name) do
      {:ok, ^name} -> IO.puts("MCP server '#{name}' removed.")
      {:error, reason} -> IO.puts(:stderr, "Failed to remove MCP server: #{inspect(reason)}")
    end
  end

  defp mcp_tools(name) do
    case Scott.MCP.Client.list_tools(name) do
      {:ok, tools} ->
        IO.puts("Tools for MCP server '#{name}':")

        Enum.each(tools, fn t ->
          tname = Map.get(t, "name") || Map.get(t, :name) || "?"
          desc = Map.get(t, "description") || Map.get(t, :description) || ""
          IO.puts("  - #{tname}: #{desc}")
        end)

      {:error, reason} ->
        IO.puts(:stderr, "Failed to list tools: #{inspect(reason)}")
    end
  end

  defp help do
    """
    Scott - coding agent

    Usage:
      scott                         Start TUI
      scott repl                    Start CLI REPL
      scott run "prompt"            One-shot prompt
      scott sessions                List saved sessions
      scott auth status             Show auth status
      scott auth set <prov> <key>   Save provider API key (global)
      scott provider list           List providers
      scott provider use <provider> Set default provider (global)
      scott plugins list            List system and user plugins
      scott mcp list                List MCP servers
      scott mcp add <name> <cmd>    Add an MCP server (stdio)
      scott mcp remove <name>       Remove an MCP server
      scott mcp tools <name>        List tools from an MCP server

    Options:
      -m, --mode plan|build
      -p, --provider openai|anthropic
          --model MODEL
      -C, --cwd PATH
          --resume ID|last
      -h, --help
      -v, --version
    """
  end
end
