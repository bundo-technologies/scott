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
    Scott.Plugins.Context.AgentsMd
  ]

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl true
  def init(_opts) do
    Enum.each(@builtin, &register_module/1)
    {:ok, %{loaded: @builtin}}
  end

  defp register_module(mod) do
    if Code.ensure_loaded?(mod) and function_exported?(mod, :manifest, 0) do
      manifest = mod.manifest()
      Enum.each(manifest[:capabilities] || [], fn cap ->
        Scott.Plugin.Registry.register(cap, manifest[:name], mod)
      end)
    end
  end
end
