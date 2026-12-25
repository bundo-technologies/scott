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

    # User plugins are declared (not dynamically code-loaded yet).
    global_user = normalize_user_plugins(global_user)
    Scott.Plugin.Registry.put_user_plugins(global_user)

    %{loaded: @builtin, internal: internal_plugins, user_plugins: global_user}
  end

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
