defmodule Scott.Plugin.Manager do
  use GenServer

  @builtin [
    Scott.Plugins.LLM.OpenAICompat,
    Scott.Plugins.LLM.Anthropic,
    Scott.Plugins.Tools.ReadFile,
    Scott.Plugins.Tools.ListDir,
    Scott.Plugins.Tools.Glob,
    Scott.Plugins.Tools.Grep,
    Scott.Plugins.Tools.WriteFile,
    Scott.Plugins.Tools.EditFile,
    Scott.Plugins.Tools.Bash,
    Scott.Plugins.MCP,
    Scott.Plugins.Store.Json,
    Scott.Plugins.Context.AgentsMd,
    Scott.Plugins.UI.CLI,
    Scott.Plugins.UI.Repl,
    Scott.Plugins.UI.Tui
  ]

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def reload do
    GenServer.call(__MODULE__, :reload)
  end

  def apply_project_config(cwd) do
    GenServer.call(__MODULE__, {:apply_project_config, cwd})
  end

  def system_plugins do
    GenServer.call(__MODULE__, :system_plugins)
  end

  @impl true
  def init(_opts) do
    state = load_and_register()
    {:ok, state}
  end

  @impl true
  def handle_call(:reload, _from, _state) do
    {:reply, :ok, load_and_register()}
  end

  def handle_call(:system_plugins, _from, state) do
    {:reply, build_system_plugins(state.internal), state}
  end

  def handle_call({:apply_project_config, cwd}, _from, state) do
    global = Scott.Config.load(Scott.Config.home(), %{})
    project = Scott.Config.load(cwd, %{})

    merged =
      deep_merge(Scott.Config.user_plugins(global), Scott.Config.user_plugins(project))
      |> normalize_user_plugins()

    # Rebuild module registrations so removed/disabled trusted user plugins don't linger.
    if Process.whereis(Scott.Plugin.Registry), do: Scott.Plugin.Registry.clear_modules()
    register_builtin_plugins(state.internal)
    register_trusted_user_plugins(merged)

    Scott.Plugin.Registry.put_user_plugins(merged)
    {:reply, :ok, %{state | user_plugins: merged}}
  end

  defp load_and_register do
    internal = Scott.Config.load_internal_plugins()
    internal_plugins = internal["plugins"] || %{}
    global = Scott.Config.load(Scott.Config.home(), %{})
    global_user = Scott.Config.user_plugins(global)

    ensure_internal_file(internal_plugins)

    # Clear previously registered builtin/module registrations so disabled plugins
    # are actually removed on reload.
    if Process.whereis(Scott.Plugin.Registry), do: Scott.Plugin.Registry.clear_modules()

    register_builtin_plugins(internal_plugins)

    # User plugins are declared (not dynamically code-loaded yet) unless explicitly trusted.
    global_user = normalize_user_plugins(global_user)
    Scott.Plugin.Registry.put_user_plugins(global_user)
    register_trusted_user_plugins(global_user)

    %{loaded: @builtin, internal: internal_plugins, user_plugins: global_user}
  end

  defp register_builtin_plugins(internal_plugins) do
    Enum.each(@builtin, fn mod ->
      if Code.ensure_loaded?(mod) and function_exported?(mod, :manifest, 0) do
        manifest = mod.manifest()
        name = manifest[:name]
        enabled = internal_enabled?(internal_plugins, name)

        if enabled do
          Enum.each(manifest[:capabilities] || [], fn cap ->
            Scott.Plugin.Registry.register(cap, name, mod)
          end)
        end
      end
    end)
  end

  defp register_trusted_user_plugins(user_plugins) when is_map(user_plugins) do
    user_plugins
    |> Enum.sort_by(fn {k, _v} -> to_string(k) end)
    |> Enum.each(fn {_id, decl} ->
      register_trusted_user_plugin(decl)
    end)
  end

  defp register_trusted_user_plugins(_), do: :ok

  defp register_trusted_user_plugin(decl) when is_map(decl) do
    # Only attempt explicit trusted module loading; untrusted/path-based declarations are ignored.
    trusted = get_in_decl(decl, "trusted") == true
    enabled = get_in_decl(decl, "enabled") != false
    has_module = is_binary(get_in_decl(decl, "module"))
    has_path = is_binary(get_in_decl(decl, "path"))

    cond do
      not enabled or not trusted ->
        :ok

      has_path and not has_module ->
        # No safe path-based loading mechanism.
        :ok

      has_module ->
        case Scott.Plugin.Loader.load_trusted(decl) do
          {:ok, %{module: mod, manifest: manifest}} ->
            name =
              manifest[:name] || manifest["name"] || get_in_decl(decl, "id") ||
                get_in_decl(decl, "name")

            caps = manifest[:capabilities] || manifest["capabilities"] || []

            Enum.each(caps, fn cap ->
              cap_atom = if is_atom(cap), do: cap, else: safe_capability_atom(cap)
              if is_atom(cap_atom), do: Scott.Plugin.Registry.register(cap_atom, name, mod)
            end)

          {:error, _reason} ->
            :ok
        end

      true ->
        :ok
    end
  end

  defp register_trusted_user_plugin(_), do: :ok

  defp get_in_decl(map, key) when is_map(map) and is_binary(key) do
    case Map.fetch(map, key) do
      {:ok, v} ->
        v

      :error ->
        atom_key =
          try do
            String.to_existing_atom(key)
          rescue
            _ -> nil
          end

        if atom_key, do: Map.get(map, atom_key), else: nil
    end
  end

  defp safe_capability_atom(cap) when is_binary(cap) do
    try do
      String.to_existing_atom(cap)
    rescue
      _ -> nil
    end
  end

  defp safe_capability_atom(_), do: nil

  defp internal_enabled?(internal_plugins, name) do
    case Map.get(internal_plugins, name) do
      %{"enabled" => false} -> false
      %{enabled: false} -> false
      _ -> true
    end
  end

  defp build_system_plugins(internal_plugins) do
    @builtin
    |> Enum.filter(fn mod ->
      Code.ensure_loaded?(mod) and function_exported?(mod, :manifest, 0)
    end)
    |> Enum.map(fn mod ->
      m = mod.manifest()
      name = m[:name]
      caps = m[:capabilities] || []

      %{
        "id" => name,
        "capabilities" => Enum.map(caps, &to_string/1),
        "enabled" => internal_enabled?(internal_plugins, name),
        "source" => "builtin",
        "module" => inspect(mod)
      }
    end)
    |> Enum.sort_by(& &1["id"])
  end

  defp ensure_internal_file(internal_plugins) do
    path = Scott.Config.internal_plugins_path()

    if not File.exists?(path) do
      plugins =
        @builtin
        |> Enum.filter(fn mod ->
          Code.ensure_loaded?(mod) and function_exported?(mod, :manifest, 0)
        end)
        |> Map.new(fn mod ->
          m = mod.manifest()

          {m[:name],
           %{
             "enabled" => true,
             "builtin" => true,
             "capabilities" => Enum.map(m[:capabilities] || [], &to_string/1)
           }}
        end)
        |> Map.merge(internal_plugins)

      File.mkdir_p!(Path.dirname(path))
      File.write!(path, JSON.encode!(%{"version" => 1, "plugins" => plugins}))
    end
  rescue
    _ -> :ok
  end

  defp deep_merge(left, right) when is_map(left) and is_map(right) do
    Map.merge(left, right, fn _k, l, r ->
      if is_map(l) and is_map(r), do: deep_merge(l, r), else: r
    end)
  end

  defp deep_merge(_l, r), do: r

  defp normalize_user_plugins(map) when is_map(map) do
    case Scott.Plugin.Loader.load_all(map) do
      {:ok, plugins} -> Map.new(plugins, fn p -> {p.id, stringify(Map.from_struct(p))} end)
      {:error, _} -> map
    end
  end

  defp normalize_user_plugins(other), do: other

  defp stringify(map) when is_map(map),
    do: Map.new(map, fn {k, v} -> {to_string(k), stringify(v)} end)

  defp stringify(list) when is_list(list), do: Enum.map(list, &stringify/1)
  defp stringify(v), do: v
end
