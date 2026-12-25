defmodule Scott.PluginManifestTest do
  use ExUnit.Case, async: true

  alias Scott.Plugin.Loader
  alias Scott.Plugin.Manifest
  alias Scott.Plugin.UserPlugin

  describe "UserPlugin.validate/1" do
    test "accepts declaration with id and defaults enabled to true" do
      assert {:ok, %UserPlugin{} = plugin} = UserPlugin.validate(%{"id" => "my.plugin"})
      assert plugin.id == "my.plugin"
      assert plugin.enabled == true
      assert plugin.path == nil
      assert plugin.config == %{}
      assert plugin.capabilities == []
    end

    test "accepts declaration with name instead of id" do
      assert {:ok, plugin} = UserPlugin.validate(%{"name" => "tool.demo"})
      assert plugin.id == "tool.demo"
    end

    test "accepts optional fields" do
      decl = %{
        "id" => "demo",
        "enabled" => false,
        "path" => "/tmp/demo.exs",
        "config" => %{"k" => "v"},
        "capabilities" => ["tools", "context"]
      }

      assert {:ok, plugin} = UserPlugin.validate(decl)
      assert plugin.enabled == false
      assert plugin.path == "/tmp/demo.exs"
      assert plugin.config == %{"k" => "v"}
      assert plugin.capabilities == ["tools", "context"]
    end

    test "rejects missing id/name" do
      assert {:error, reason} = UserPlugin.validate(%{"enabled" => true})
      assert reason =~ "id"
    end

    test "rejects empty id" do
      assert {:error, _} = UserPlugin.validate(%{"id" => "   "})
    end

    test "rejects non-boolean enabled" do
      assert {:error, reason} = UserPlugin.validate(%{"id" => "x", "enabled" => "yes"})
      assert reason =~ "enabled"
    end

    test "rejects non-map config" do
      assert {:error, reason} = UserPlugin.validate(%{"id" => "x", "config" => []})
      assert reason =~ "config"
    end

    test "rejects non-string capabilities" do
      assert {:error, reason} = UserPlugin.validate(%{"id" => "x", "capabilities" => ["ok", 1]})
      assert reason =~ "capabilities"
    end

    test "rejects non-map declaration" do
      assert {:error, reason} = UserPlugin.validate("nope")
      assert reason =~ "map"
    end
  end

  describe "Manifest.normalize_all/1" do
    test "normalizes a list of declarations" do
      assert {:ok, [a, b]} =
               Manifest.normalize_all([
                 %{"id" => "a"},
                 %{"name" => "b", "enabled" => false}
               ])

      assert a.id == "a"
      assert b.id == "b"
      assert b.enabled == false
    end

    test "normalizes a keyed manifest inferring id from key" do
      manifest = %{
        "tool.demo" => %{"enabled" => false, "config" => %{"x" => 1}},
        "ctx.demo" => %{"path" => "/tmp/ctx.exs"}
      }

      assert {:ok, plugins} = Manifest.normalize_all(manifest)
      assert Enum.map(plugins, & &1.id) == ["ctx.demo", "tool.demo"]
      assert Enum.find(plugins, &(&1.id == "tool.demo")).enabled == false
      assert Enum.find(plugins, &(&1.id == "tool.demo")).config == %{"x" => 1}
    end

    test "returns error with context for invalid entry" do
      assert {:error, reason} = Manifest.normalize_all([%{"id" => "ok"}, %{"enabled" => true}])
      assert reason =~ "index 1"
    end

    test "empty manifest returns empty list" do
      assert {:ok, []} = Manifest.normalize_all(%{})
      assert {:ok, []} = Manifest.normalize_all([])
    end
  end

  describe "Loader.load/1" do
    test "validates declaration and returns normalized plugin" do
      assert {:ok, %UserPlugin{id: "safe.plugin", enabled: true}} =
               Loader.load(%{"name" => "safe.plugin"})
    end

    test "returns error for invalid declaration" do
      assert {:error, reason} = Loader.load(%{"path" => "/tmp/x.exs"})
      assert reason =~ "id"
    end

    test "does not load arbitrary code paths (safe by default)" do
      dir = Path.join(System.tmp_dir!(), "scott-plugin-#{System.unique_integer([:positive])}")
      File.mkdir_p!(dir)
      path = Path.join(dir, "boom.exs")
      File.write!(path, "raise \"should not be loaded\"")

      decl = %{"id" => "boom", "path" => path, "enabled" => true}

      # Loader only validates; it must not execute the file.
      assert {:ok, %UserPlugin{id: "boom", path: ^path}} = Loader.load(decl)
    end

    test "load_all validates keyed manifest" do
      assert {:ok, [%UserPlugin{id: "a"}]} = Loader.load_all(%{"a" => %{"enabled" => true}})
    end
  end
end
