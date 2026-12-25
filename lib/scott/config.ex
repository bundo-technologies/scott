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
    |> deep_merge(load_auth())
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

  def home do
    System.get_env("HOME") || System.user_home!()
  end

  def global_path, do: Path.join([home(), ".config", "scott", "config.json"])

  def internal_plugins_path,
    do: Path.join([home(), ".config", "scott", "internal", "plugins.json"])

  def auth_path, do: Path.join([home(), ".config", "scott", "auth.json"])

  def mcp_path, do: Path.join([home(), ".config", "scott", "mcp.json"])

  def project_path(cwd), do: Path.join([cwd, ".scott", "config.json"])

  def load_mcp_config do
    read_json(mcp_path())
  end

  def save_mcp_config(config) when is_map(config) do
    path = mcp_path()
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, JSON.encode!(config))
    File.chmod(path, 0o600)
    :ok
  rescue
    e -> {:error, e}
  end

  def save_auth(provider, api_key) when is_binary(provider) and is_binary(api_key) do
    path = auth_path()
    existing = read_json(path)
    updated = put_in_path(existing, [provider, "api_key"], api_key)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, JSON.encode!(updated))
    File.chmod(path, 0o600)
    :ok
  rescue
    e -> {:error, e}
  end

  def auth_status do
    auth = read_json(auth_path())

    %{
      openai: has_key?(auth, "openai"),
      anthropic: has_key?(auth, "anthropic"),
      path: auth_path()
    }
  end

  defp has_key?(auth, provider) do
    key = get(auth, [provider, "api_key"])
    is_binary(key) and key != ""
  end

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
    global = read_json(global_path())

    case get(global, ["default_provider"]) do
      nil -> global
      p -> Map.put_new(global, "provider", p)
    end
  end

  defp load_project(cwd) do
    read_json(project_path(cwd))
  end

  defp load_auth do
    auth = read_json(auth_path())

    Enum.reduce(auth, %{}, fn
      {provider, %{"api_key" => key}}, acc
      when is_binary(provider) and is_binary(key) and key != "" ->
        acc
        |> ensure_provider_map(provider)
        |> put_in_path(["providers", provider, "api_key"], key)
        |> then(fn a ->
          # keep legacy keys too
          if provider in ["openai", "anthropic"],
            do: put_in_path(a, [provider, "api_key"], key),
            else: a
        end)

      _, acc ->
        acc
    end)
  end

  defp ensure_provider_map(acc, provider) do
    providers = get(acc, ["providers"]) || %{}
    p = Map.get(providers, provider) || %{}
    put_in_path(acc, ["providers"], Map.put(providers, provider, p))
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
