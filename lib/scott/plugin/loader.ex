defmodule Scott.Plugin.Loader do
  @moduledoc false

  alias Scott.Plugin.Manifest
  alias Scott.Plugin.UserPlugin

  @type trusted_load :: %{
          plugin: UserPlugin.t(),
          module: module(),
          manifest: map()
        }

  @doc """
  Validates a user plugin declaration.

  Safe by default: this function DOES NOT load or execute plugin code from `path`.
  It only validates/normalizes the declaration so callers can inspect it.

  Returns `{:ok, %Scott.Plugin.UserPlugin{}}` or `{:error, reason}`.
  """
  @spec load(map()) :: {:ok, UserPlugin.t()} | {:error, String.t()}
  def load(decl) when is_map(decl) do
    case Manifest.normalize(decl) do
      {:ok, %UserPlugin{} = plugin} ->
        {:ok, plugin}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def load(_), do: {:error, "plugin declaration must be a map"}

  @spec validate(map()) :: {:ok, UserPlugin.t()} | {:error, String.t()}
  def validate(decl), do: load(decl)

  @doc """
  Validates a manifest (list or keyed map) of user plugin declarations.
  Returns `{:ok, [%Scott.Plugin.UserPlugin{}]}` or `{:error, reason}`.
  """
  @spec load_all(list() | map()) :: {:ok, [UserPlugin.t()]} | {:error, String.t()}
  def load_all(decls) do
    Manifest.normalize_all(decls)
  end

  @doc """
  Safely resolves a trusted user plugin module.

  Security model:
  - Does NOT eval or compile arbitrary files from `path`.
  - Only allows loading when `trusted: true`.
  - Only resolves an existing, already-available module by name (no dynamic atom creation).
  - Requires the module to implement `manifest/0`.
  - If `path` is provided, returns `{:error, :not_trusted_or_unsupported}` because
    path-based code loading is not supported.

  Returns `{:ok, %{plugin: plugin, module: module, manifest: manifest}}` or `{:error, reason}`.
  """
  @spec load_trusted(map() | UserPlugin.t()) :: {:ok, trusted_load()} | {:error, String.t()}
  def load_trusted(%UserPlugin{} = plugin) do
    do_load_trusted(plugin)
  end

  def load_trusted(decl) when is_map(decl) do
    with {:ok, plugin} <- load(decl) do
      do_load_trusted(plugin)
    end
  end

  def load_trusted(_), do: {:error, "plugin declaration must be a map"}

  defp do_load_trusted(%UserPlugin{enabled: false} = plugin) do
    {:error, "plugin #{inspect(plugin.id)}: disabled"}
  end

  defp do_load_trusted(%UserPlugin{trusted: false} = plugin) do
    {:error,
     "plugin #{inspect(plugin.id)}: not trusted (set \"trusted\": true to enable explicit module loading)"}
  end

  defp do_load_trusted(%UserPlugin{path: path} = plugin) when is_binary(path) do
    {:error,
     "plugin #{inspect(plugin.id)}: not_trusted_or_unsupported (path-based loading is not supported; use a trusted existing module)"}
  end

  defp do_load_trusted(%UserPlugin{module: nil} = plugin) do
    {:error,
     "plugin #{inspect(plugin.id)}: not_trusted_or_unsupported (missing \"module\"; path-based loading is not supported)"}
  end

  defp do_load_trusted(%UserPlugin{module: module_name} = plugin) when is_binary(module_name) do
    with {:ok, mod} <- resolve_module(module_name, plugin.id),
         {:ok, manifest} <- fetch_manifest(mod, plugin.id) do
      {:ok, %{plugin: plugin, module: mod, manifest: manifest}}
    end
  end

  defp resolve_module(module_name, plugin_id) do
    atom_name =
      if String.starts_with?(module_name, "Elixir.") do
        module_name
      else
        "Elixir." <> module_name
      end

    mod =
      try do
        String.to_existing_atom(atom_name)
      rescue
        _ -> nil
      end

    cond do
      not is_atom(mod) ->
        {:error,
         "plugin #{inspect(plugin_id)}: module not found/available: #{inspect(module_name)}"}

      not Code.ensure_loaded?(mod) ->
        {:error, "plugin #{inspect(plugin_id)}: module not loaded: #{inspect(module_name)}"}

      true ->
        {:ok, mod}
    end
  end

  defp fetch_manifest(mod, plugin_id) do
    if function_exported?(mod, :manifest, 0) do
      manifest = mod.manifest()

      cond do
        not is_map(manifest) ->
          {:error, "plugin #{inspect(plugin_id)}: invalid manifest (expected map)"}

        not is_binary(manifest[:name]) and not is_binary(manifest["name"]) ->
          {:error, "plugin #{inspect(plugin_id)}: invalid manifest (missing name)"}

        true ->
          {:ok, manifest}
      end
    else
      {:error,
       "plugin #{inspect(plugin_id)}: module #{inspect(mod)} does not implement manifest/0"}
    end
  end
end
