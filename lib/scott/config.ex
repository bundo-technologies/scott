defmodule Scott.Config do
  @moduledoc false

  @default %{
    provider: "openai",
    model: nil,
    mode: "build",
    openai: %{
      base_url: "https://api.openai.com/v1",
      api_key: nil,
      model: "gpt-4.1-mini"
    },
    anthropic: %{
      base_url: "https://api.anthropic.com",
      api_key: nil,
      model: "claude-sonnet-4-20250514",
      version: "2023-06-01"
    },
    permissions: %{
      "read_file" => "allow",
      "list_dir" => "allow",
      "glob" => "allow",
      "grep" => "allow",
      "write_file" => "ask",
      "edit_file" => "ask",
      "bash" => "ask"
    }
  }

  def load(cwd \\ File.cwd!(), overrides \\ %{}) do
    @default
    |> deep_merge(load_global())
    |> deep_merge(load_project(cwd))
    |> deep_merge(load_env())
    |> deep_merge(normalize(overrides))
  end

  def get(config, path) when is_list(path) do
    Enum.reduce(path, config, fn key, acc ->
      cond do
        is_map(acc) -> Map.get(acc, to_string(key)) || Map.get(acc, to_atom_key(key))
        true -> nil
      end
    end)
  end

  defp to_atom_key(k) when is_atom(k), do: k
  defp to_atom_key(k) when is_binary(k) do
    String.to_existing_atom(k)
  rescue
    _ -> nil
  end

  def mode(config), do: get(config, [:mode]) || "build"
  def provider(config), do: get(config, [:provider]) || "openai"

  def model(config) do
    case get(config, [:model]) do
      nil ->
        provider = provider(config)
        get(config, [provider, "model"]) || get(config, [String.to_atom(provider), :model])

      model ->
        model
    end
  end

  def permission(config, tool) do
    perms = get(config, [:permissions]) || %{}
    Map.get(perms, tool) || Map.get(perms, to_string(tool)) || "ask"
  end

  def global_path, do: Path.join([System.user_home!(), ".config", "scott", "config.json"])
  def internal_plugins_path, do: Path.join([System.user_home!(), ".config", "scott", "internal", "plugins.json"])
  def project_path(cwd), do: Path.join([cwd, ".scott", "config.json"])

  def load_internal_plugins do
    read_json(internal_plugins_path())
  end

  def user_plugins(config) do
    get(config, ["userPlugins"]) || %{}
  end

  def put(config, path, value) when is_list(path) do
    put_in_path(config, Enum.map(path, &to_string_key/1), value)
  end

  defp load_global do
    path = Path.join([System.user_home!(), ".config", "scott", "config.json"])
    read_json(path)
  end

  defp load_project(cwd) do
    path = Path.join([cwd, ".scott", "config.json"])
    read_json(path)
  end

  defp load_env do
    %{}
    |> maybe_put(["provider"], System.get_env("SCOTT_PROVIDER"))
    |> maybe_put(["model"], System.get_env("SCOTT_MODEL"))
    |> maybe_put(["mode"], System.get_env("SCOTT_MODE"))
    |> maybe_put(["openai", "base_url"], System.get_env("SCOTT_OPENAI_BASE_URL"))
    |> maybe_put(["openai", "api_key"], System.get_env("SCOTT_OPENAI_API_KEY"))
    |> maybe_put(["openai", "model"], System.get_env("SCOTT_OPENAI_MODEL"))
    |> maybe_put(["anthropic", "base_url"], System.get_env("SCOTT_ANTHROPIC_BASE_URL"))
    |> maybe_put(["anthropic", "api_key"], System.get_env("SCOTT_ANTHROPIC_API_KEY"))
    |> maybe_put(["anthropic", "model"], System.get_env("SCOTT_ANTHROPIC_MODEL"))
    |> maybe_put(["anthropic", "version"], System.get_env("SCOTT_ANTHROPIC_VERSION"))
  end

  defp read_json(path) do
    case File.read(path) do
      {:ok, data} ->
        case JSON.decode(data) do
          {:ok, map} when is_map(map) -> map
          _ -> %{}
        end

      _ ->
        %{}
    end
  end

  defp maybe_put(map, _path, nil), do: map
  defp maybe_put(map, _path, ""), do: map
  defp maybe_put(map, path, value), do: put_in_path(map, path, value)

  defp put_in_path(map, [key], value), do: Map.put(map, key, value)

  defp put_in_path(map, [key | rest], value) do
    child = Map.get(map, key)
    child = if is_map(child), do: child, else: %{}
    Map.put(map, key, put_in_path(child, rest, value))
  end

  defp deep_merge(left, right) when is_map(left) and is_map(right) do
    Map.merge(left, right, fn _k, l, r ->
      if is_map(l) and is_map(r), do: deep_merge(l, r), else: r
    end)
  end

  defp deep_merge(_left, right), do: right

  defp normalize(map) when is_map(map) do
    Map.new(map, fn {k, v} -> {to_string_key(k), normalize(v)} end)
  end

  defp normalize(v), do: v

  defp to_string_key(k) when is_atom(k), do: Atom.to_string(k)
  defp to_string_key(k), do: k
end
