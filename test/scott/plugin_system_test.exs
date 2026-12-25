defmodule Scott.PluginSystemTest do
  use ExUnit.Case, async: false

  setup do
    {:ok, _} = Application.ensure_all_started(:scott)

    global_path = Scott.Config.global_path()
    internal_path = Scott.Config.internal_plugins_path()

    global_backup = read_backup(global_path)
    internal_backup = read_backup(internal_path)

    on_exit(fn ->
      restore_backup(global_path, global_backup)
      restore_backup(internal_path, internal_backup)

      if Process.whereis(Scott.Plugin.Manager) do
        _ = Scott.Plugin.Manager.reload()
      end
    end)

    :ok
  end

  test "internal/plugins.json disable prevents registration (capability lookup) with temp HOME" do
    tmp_home = mk_tmp_dir("scott-home")
    internal_path = Path.join([tmp_home, ".config", "scott", "internal", "plugins.json"])

    # "temp HOME" isolation: point HOME at a temp dir and also place the internal
    # plugins file at the path Config resolves (System.user_home!/HOME behavior can
    # vary by runtime), by temporarily swapping the real internal config file.
    write_json!(internal_path, %{
      "version" => 1,
      "plugins" => %{
        "read_file" => %{"enabled" => false, "builtin" => true, "capabilities" => ["tool"]}
      }
    })

    write_json!(Scott.Config.internal_plugins_path(), %{
      "version" => 1,
      "plugins" => %{
        "read_file" => %{"enabled" => false, "builtin" => true, "capabilities" => ["tool"]}
      }
    })

    original_home = System.get_env("HOME")
    System.put_env("HOME", tmp_home)

    try do
      assert :ok == Scott.Plugin.Manager.reload()
      assert :error == Scott.Plugin.Registry.lookup(:tool, "read_file")
      assert {:ok, Scott.Plugins.Tools.ListDir} == Scott.Plugin.Registry.lookup(:tool, "list_dir")
    after
      restore_home(original_home)
    end
  end

  test "userPlugins merge/normalize shape" do
    tmp_home = mk_tmp_dir("scott-home-merge")
    project = mk_tmp_dir("scott-project")

    global_config = %{
      "userPlugins" => %{
        "demo.tool" => %{
          "enabled" => true,
          "config" => %{"a" => 1, "nested" => %{"keep" => true}},
          "capabilities" => ["tool"]
        }
      }
    }

    project_config = %{
      "userPlugins" => %{
        "demo.tool" => %{
          "enabled" => false,
          "config" => %{"nested" => %{"override" => true}, "b" => 2}
        }
      }
    }

    # Write to temp HOME (for environments where HOME is respected) and to the real
    # global config path (for System.user_home!() behavior), then restore in setup.
    write_json!(Path.join([tmp_home, ".config", "scott", "config.json"]), global_config)
    write_json!(Scott.Config.global_path(), global_config)
    write_project_config(project, project_config)

    original_home = System.get_env("HOME")
    System.put_env("HOME", tmp_home)

    try do
      assert :ok == Scott.Plugin.Manager.reload()
      assert :ok == Scott.Plugin.Manager.apply_project_config(project)

      assert %{
               "demo.tool" => %{
                 "id" => "demo.tool",
                 "enabled" => false,
                 "trusted" => false,
                 "path" => nil,
                 "module" => nil,
                 "config" => %{
                   "a" => 1,
                   "b" => 2,
                   "nested" => %{"keep" => true, "override" => true}
                 },
                 "capabilities" => ["tool"]
               }
             } == Scott.Plugin.Registry.user_plugins()
    after
      restore_home(original_home)
    end
  end

  test "Registry list/lookup basics" do
    cap = :"test_cap_#{System.unique_integer([:positive])}"
    mod_a = Scott.Plugins.Tools.ReadFile
    mod_b = Scott.Plugins.Tools.ListDir

    assert :ok == Scott.Plugin.Registry.register(cap, "z_tool", mod_a)
    assert :ok == Scott.Plugin.Registry.register(cap, "a_tool", mod_b)

    assert {:ok, mod_b} == Scott.Plugin.Registry.lookup(cap, "a_tool")
    assert :error == Scott.Plugin.Registry.lookup(cap, "missing")

    assert [
             %{name: "a_tool", module: mod_b},
             %{name: "z_tool", module: mod_a}
           ] == Scott.Plugin.Registry.list(cap)
  end

  defp write_project_config(project, content) do
    path = Path.join([project, ".scott", "config.json"])
    write_json!(path, content)
  end

  defp write_json!(path, content) do
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, JSON.encode!(content))
  end

  defp mk_tmp_dir(prefix) do
    path = Path.join(System.tmp_dir!(), "#{prefix}-#{System.unique_integer([:positive])}")
    File.mkdir_p!(path)
    path
  end

  defp read_backup(path) do
    case File.read(path) do
      {:ok, content} -> {:exists, content}
      _ -> :missing
    end
  end

  defp restore_backup(path, {:exists, content}) do
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, content)
  end

  defp restore_backup(path, :missing) do
    File.rm(path)
  end

  defp restore_home(nil), do: System.delete_env("HOME")
  defp restore_home(home), do: System.put_env("HOME", home)
end
