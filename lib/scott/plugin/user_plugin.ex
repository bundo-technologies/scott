defmodule Scott.Plugin.UserPlugin do
  @moduledoc false

  @enforce_keys [:id]
  defstruct [:id, :path, :module, enabled: true, trusted: false, config: %{}, capabilities: []]

  @type t :: %__MODULE__{
          id: String.t(),
          path: String.t() | nil,
          module: String.t() | nil,
          enabled: boolean(),
          trusted: boolean(),
          config: map(),
          capabilities: [String.t()]
        }

  @spec validate(map()) :: {:ok, t()} | {:error, String.t()}
  def validate(decl) when is_map(decl) do
    with {:ok, id} <- fetch_id(decl),
         {:ok, enabled} <- fetch_enabled(decl),
         {:ok, trusted} <- fetch_trusted(decl),
         {:ok, path} <- fetch_path(decl),
         {:ok, module} <- fetch_module(decl),
         {:ok, config} <- fetch_config(decl),
         {:ok, capabilities} <- fetch_capabilities(decl) do
      {:ok,
       %__MODULE__{
         id: id,
         enabled: enabled,
         trusted: trusted,
         path: path,
         module: module,
         config: config,
         capabilities: capabilities
       }}
    end
  end

  def validate(_), do: {:error, "plugin declaration must be a map"}

  @spec validate!(map()) :: t()
  def validate!(decl) do
    case validate(decl) do
      {:ok, v} -> v
      {:error, reason} -> raise ArgumentError, reason
    end
  end

  defp fetch_id(decl) do
    id = get(decl, "id") || get(decl, "name")

    cond do
      is_binary(id) and String.trim(id) != "" -> {:ok, String.trim(id)}
      is_atom(id) and not is_nil(id) -> {:ok, Atom.to_string(id)}
      true -> {:error, "plugin declaration requires a non-empty \"id\" or \"name\""}
    end
  end

  defp fetch_enabled(decl) do
    case get(decl, "enabled") do
      nil -> {:ok, true}
      v when is_boolean(v) -> {:ok, v}
      _ -> {:error, "plugin \"enabled\" must be a boolean"}
    end
  end

  defp fetch_trusted(decl) do
    case get(decl, "trusted") do
      nil -> {:ok, false}
      v when is_boolean(v) -> {:ok, v}
      _ -> {:error, "plugin \"trusted\" must be a boolean"}
    end
  end

  defp fetch_path(decl) do
    case get(decl, "path") do
      nil ->
        {:ok, nil}

      v when is_binary(v) ->
        if String.trim(v) == "",
          do: {:error, "plugin \"path\" must be a non-empty string"},
          else: {:ok, v}

      _ ->
        {:error, "plugin \"path\" must be a non-empty string"}
    end
  end

  defp fetch_module(decl) do
    case get(decl, "module") do
      nil ->
        {:ok, nil}

      v when is_binary(v) ->
        if String.trim(v) == "",
          do: {:error, "plugin \"module\" must be a non-empty string"},
          else: {:ok, String.trim(v)}

      _ ->
        {:error, "plugin \"module\" must be a non-empty string"}
    end
  end

  defp fetch_config(decl) do
    case get(decl, "config") do
      nil -> {:ok, %{}}
      v when is_map(v) -> {:ok, v}
      _ -> {:error, "plugin \"config\" must be a map"}
    end
  end

  defp fetch_capabilities(decl) do
    case get(decl, "capabilities") do
      nil ->
        {:ok, []}

      v when is_list(v) ->
        if Enum.all?(v, &is_binary/1) do
          {:ok, v}
        else
          {:error, "plugin \"capabilities\" must be a list of strings"}
        end

      _ ->
        {:error, "plugin \"capabilities\" must be a list of strings"}
    end
  end

  defp get(map, key) when is_binary(key) do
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
end
