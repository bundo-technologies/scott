defmodule Scott.Plugin.Manifest do
  @moduledoc false

  alias Scott.Plugin.UserPlugin

  @spec normalize(map()) :: {:ok, UserPlugin.t()} | {:error, String.t()}
  def normalize(decl) when is_map(decl) do
    UserPlugin.validate(decl)
  end

  def normalize(_), do: {:error, "plugin declaration must be a map"}

  @doc """
  Normalizes a manifest that may be:
  - a list of plugin declaration maps
  - a map keyed by plugin id/name => declaration map (id inferred from key)

  Returns `{:ok, [%Scott.Plugin.UserPlugin{}]}` or `{:error, reason}`.
  """
  @spec normalize_all(list() | map()) :: {:ok, [UserPlugin.t()]} | {:error, String.t()}
  def normalize_all(decls) when is_list(decls) do
    decls
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {decl, idx}, {:ok, acc} ->
      case normalize(decl) do
        {:ok, plugin} ->
          {:cont, {:ok, [plugin | acc]}}

        {:error, reason} ->
          {:halt, {:error, "plugin at index #{idx}: #{reason}"}}
      end
    end)
    |> case do
      {:ok, plugins} -> {:ok, Enum.reverse(plugins)}
      err -> err
    end
  end

  def normalize_all(decls) when is_map(decls) do
    # Treat as keyed manifest when values are maps; otherwise treat as a single declaration.
    if keyed_manifest?(decls) do
      decls
      |> Enum.sort_by(fn {k, _v} -> to_string(k) end)
      |> Enum.reduce_while({:ok, []}, fn {key, value}, {:ok, acc} ->
        decl = ensure_id(value, key)

        case normalize(decl) do
          {:ok, plugin} ->
            {:cont, {:ok, [plugin | acc]}}

          {:error, reason} ->
            {:halt, {:error, "plugin #{inspect(key)}: #{reason}"}}
        end
      end)
      |> case do
        {:ok, plugins} -> {:ok, Enum.reverse(plugins)}
        err -> err
      end
    else
      case normalize(decls) do
        {:ok, plugin} -> {:ok, [plugin]}
        err -> err
      end
    end
  end

  def normalize_all(_), do: {:error, "plugin manifest must be a list or map"}

  defp keyed_manifest?(map) when is_map(map) do
    # Heuristic: a single declaration usually has "id"/"name" or plugin fields.
    # A keyed manifest is a map whose values are maps (declarations), or an empty map.
    not single_declaration?(map) and Enum.all?(map, fn {_k, v} -> is_map(v) end)
  end

  defp single_declaration?(map) do
    Map.has_key?(map, "id") or Map.has_key?(map, :id) or
      Map.has_key?(map, "name") or Map.has_key?(map, :name) or
      Map.has_key?(map, "path") or Map.has_key?(map, :path) or
      Map.has_key?(map, "enabled") or Map.has_key?(map, :enabled) or
      Map.has_key?(map, "config") or Map.has_key?(map, :config) or
      Map.has_key?(map, "capabilities") or Map.has_key?(map, :capabilities) or
      Map.has_key?(map, "trusted") or Map.has_key?(map, :trusted) or
      Map.has_key?(map, "module") or Map.has_key?(map, :module)
  end

  defp ensure_id(value, key) when is_map(value) do
    cond do
      Map.has_key?(value, "id") or Map.has_key?(value, :id) or
        Map.has_key?(value, "name") or Map.has_key?(value, :name) ->
        value

      true ->
        Map.put(value, "id", to_string(key))
    end
  end
end
