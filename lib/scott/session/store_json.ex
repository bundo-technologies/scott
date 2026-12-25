defmodule Scott.Session.StoreJSON do
  @moduledoc false

  def root(cwd), do: Path.join([cwd, ".scott", "sessions"])

  def session_dir(cwd, id), do: Path.join(root(cwd), id)

  def save(cwd, id, meta, messages) do
    dir = session_dir(cwd, id)
    File.mkdir_p!(dir)
    write_json!(Path.join(dir, "meta.json"), stringify(meta))
    write_json!(Path.join(dir, "messages.json"), stringify(messages))
    :ok
  end

  def load(cwd, id) do
    dir = session_dir(cwd, id)

    with {:ok, meta} <- read_json(Path.join(dir, "meta.json")),
         {:ok, messages} <- read_json(Path.join(dir, "messages.json")) do
      {:ok, %{meta: meta, messages: messages}}
    end
  end

  def list(cwd) do
    root = root(cwd)

    case File.ls(root) do
      {:ok, ids} ->
        ids
        |> Enum.map(fn id ->
          case read_json(Path.join([root, id, "meta.json"])) do
            {:ok, meta} -> Map.put(meta, "id", id)
            _ -> %{"id" => id}
          end
        end)
        |> Enum.sort_by(&(&1["updated_at"] || ""), :desc)

      _ ->
        []
    end
  end

  def resolve do
    case safe_lookup(:store, "json") do
      {:ok, mod} -> mod
      _ -> __MODULE__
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

  defp write_json!(path, data) do
    tmp = path <> ".tmp"
    File.write!(tmp, JSON.encode!(data))
    File.rename!(tmp, path)
  end

  defp read_json(path) do
    case File.read(path) do
      {:ok, data} ->
        case JSON.decode(data) do
          {:ok, value} -> {:ok, value}
          {:error, err} -> {:error, err}
        end

      _ ->
        {:error, :not_found}
    end
  end

  defp stringify(%{__struct__: _} = s), do: s |> Map.from_struct() |> stringify()

  defp stringify(map) when is_map(map) do
    Map.new(map, fn {k, v} -> {to_string(k), stringify(v)} end)
  end

  defp stringify(list) when is_list(list), do: Enum.map(list, &stringify/1)

  defp stringify(atom) when is_atom(atom) and atom not in [true, false, nil],
    do: Atom.to_string(atom)

  defp stringify(other), do: other
end
