defmodule Scott.PluginInternalConfigTest do
  use ExUnit.Case, async: false

  setup do
    if Process.whereis(Scott.Plugin.Registry), do: Scott.Plugin.Registry.put_user_plugins(%{})
    :ok
  end

  test "load_internal_plugins returns a map" do
    result = Scott.Config.load_internal_plugins()
    assert is_map(result)
  end

  test "load_internal_plugins reads internal plugins file" do
    path = Scott.Config.internal_plugins_path()
    File.mkdir_p!(Path.dirname(path))
    payload = %{"version" => 1, "plugins" => %{"tool.read_file" => %{"enabled" => false, "builtin" => true}}}
    File.write!(path, JSON.encode!(payload))

    assert %{"version" => 1, "plugins" => plugins} = Scott.Config.load_internal_plugins()
    assert plugins["tool.read_file"]["enabled"] == false
  end

  test "Manager.reload creates internal plugins file when missing" do
    _ = Application.ensure_all_started(:scott)
    path = Scott.Config.internal_plugins_path()
    # reload should ensure file exists (creates default when missing)
    assert :ok == Scott.Plugin.Manager.reload()
    assert File.exists?(path)
    decoded = JSON.decode!(File.read!(path))
    assert decoded["version"] == 1
    assert is_map(decoded["plugins"])
  end

  test "Manager.apply_project_config merges global and project userPlugins" do
    _ = Application.ensure_all_started(:scott)

    cwd = Path.join(System.tmp_dir!(), "scott-proj-#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(cwd, ".scott"))
    File.write!(Path.join(cwd, ".scott/config.json"), JSON.encode!(%{"userPlugins" => %{"tool.demo" => %{"enabled" => false}}}))

    assert :ok == Scott.Plugin.Manager.apply_project_config(cwd)
    plugins = Scott.Plugin.Registry.user_plugins()
    assert get_in(plugins, ["tool.demo", "enabled"]) == false
  end
end
