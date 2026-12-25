defmodule Scott.PluginManagerTest do
  use ExUnit.Case, async: false

  test "applies project userPlugins over global" do
    cwd = Path.join(System.tmp_dir!(), "scott-plugin-#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(cwd, ".scott"))
    File.write!(Path.join(cwd, ".scott/config.json"), JSON.encode!(%{"userPlugins" => %{"tool.demo" => %{"enabled" => false}}}))

    # ensure manager is running
    _ = Application.ensure_all_started(:scott)
    assert :ok == Scott.Plugin.Manager.apply_project_config(cwd)
    plugins = Scott.Plugin.Registry.user_plugins()
    assert get_in(plugins, ["tool.demo", "enabled"]) == false
  end
end
