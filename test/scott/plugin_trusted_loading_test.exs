defmodule Scott.PluginTrustedLoadingTest do
  use ExUnit.Case, async: false

  alias Scott.Plugin.Loader
  alias Scott.Plugin.UserPlugin

  defmodule FakeUserTool do
    @behaviour Scott.Plugin

    def manifest do
      %{name: "fake_user_tool", version: "0.0.1", capabilities: [:tool]}
    end
  end

  defmodule FakeUserToolNoManifest do
  end

  setup do
    {:ok, _} = Application.ensure_all_started(:scott)

    original_home = System.get_env("HOME")
    tmp_home =
      Path.join(System.tmp_dir!(), "scott-home-trusted-#{System.unique_integer([:positive])}")

    File.mkdir_p!(tmp_home)
    System.put_env("HOME", tmp_home)

    on_exit(fn ->
      if original_home, do: System.put_env("HOME", original_home), else: System.delete_env("HOME")
      if Process.whereis(Scott.Plugin.Manager), do: Scott.Plugin.Manager.reload()
    end)

    :ok
  end

  test "untrusted plugin is rejected by trusted loader" do
    decl = %{"id" => "fake", "module" => "Scott.PluginTrustedLoadingTest.FakeUserTool"}

    assert {:ok, %UserPlugin{trusted: false}} = Loader.load(decl)
    assert {:error, reason} = Loader.load_trusted(decl)
    assert reason =~ "not trusted"
  end

  test "trusted plugin with valid module is resolved" do
    decl = %{
      "id" => "fake",
      "trusted" => true,
      "module" => "Scott.PluginTrustedLoadingTest.FakeUserTool"
    }

    assert {:ok, %{module: mod, manifest: manifest, plugin: %UserPlugin{trusted: true}}} =
             Loader.load_trusted(decl)

    assert mod == Scott.PluginTrustedLoadingTest.FakeUserTool
    assert manifest[:name] == "fake_user_tool"
    assert :tool in manifest[:capabilities]
  end

  test "invalid module is rejected" do
    decl = %{"id" => "bad", "trusted" => true, "module" => "No.Such.Module.Exists"}
    assert {:error, reason} = Loader.load_trusted(decl)
    assert reason =~ "module not found/available" or reason =~ "module not loaded"
  end

  test "module without manifest/0 is rejected" do
    decl = %{
      "id" => "bad",
      "trusted" => true,
      "module" => "Scott.PluginTrustedLoadingTest.FakeUserToolNoManifest"
    }

    assert {:error, reason} = Loader.load_trusted(decl)
    assert reason =~ "manifest/0"
  end

  test "path-based trusted loading is rejected (no arbitrary code loading)" do
    decl = %{"id" => "bad", "trusted" => true, "path" => "/tmp/some_plugin.exs"}
    assert {:error, reason} = Loader.load_trusted(decl)
    assert reason =~ "not_trusted_or_unsupported"
  end

  test "manager registers trusted user plugin and does not register untrusted one" do
    cwd = Path.join(System.tmp_dir!(), "scott-trusted-proj-#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(cwd, ".scott"))

    config = %{
      "userPlugins" => %{
        "trusted.fake" => %{
          "trusted" => true,
          "enabled" => true,
          "module" => "Scott.PluginTrustedLoadingTest.FakeUserTool"
        },
        "untrusted.fake" => %{
          "trusted" => false,
          "enabled" => true,
          "module" => "Scott.PluginTrustedLoadingTest.FakeUserTool"
        }
      }
    }

    File.write!(Path.join(cwd, ".scott/config.json"), JSON.encode!(config))

    assert :ok == Scott.Plugin.Manager.apply_project_config(cwd)

    # Trusted module registered by capability/name from manifest.
    assert {:ok, Scott.PluginTrustedLoadingTest.FakeUserTool} ==
             Scott.Plugin.Registry.lookup(:tool, "fake_user_tool")

    # Untrusted declaration must not be registered as a module capability.
    # (It may exist as declaration in user_plugins map, but no module registration under its own name.)
    assert :error == Scott.Plugin.Registry.lookup(:tool, "untrusted.fake")

    plugins = Scott.Plugin.Registry.user_plugins()
    assert get_in(plugins, ["untrusted.fake", "trusted"]) == false
    assert get_in(plugins, ["trusted.fake", "trusted"]) == true
  end
end
