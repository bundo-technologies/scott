defmodule Scott.PermissionsTest do
  use ExUnit.Case, async: true

  defp ctx(mode, perms, approver \\ nil) do
    config =
      Scott.Config.load(System.tmp_dir!(), %{
        "mode" => mode,
        "permissions" => perms
      })

    %{config: config, mode: mode, cwd: System.tmp_dir!(), approver: approver}
  end

  describe "plan mode" do
    test "denies non-read tools" do
      c = ctx("plan", %{})

      assert {:deny, reason} = Scott.Permissions.allowed?("bash", %{"cmd" => "ls"}, c)
      assert reason =~ "plan mode"
      assert reason =~ "bash"

      assert {:deny, _} = Scott.Permissions.allowed?("write_file", %{}, c)
      assert {:deny, _} = Scott.Permissions.allowed?("edit_file", %{}, c)
    end

    test "allows read tools" do
      c = ctx("plan", %{"read_file" => "allow", "list_dir" => "allow", "glob" => "allow", "grep" => "allow"})

      assert :allow = Scott.Permissions.allowed?("read_file", %{"path" => "x"}, c)
      assert :allow = Scott.Permissions.allowed?("list_dir", %{"path" => "."}, c)
      assert :allow = Scott.Permissions.allowed?("glob", %{"pattern" => "*.ex"}, c)
      assert :allow = Scott.Permissions.allowed?("grep", %{"pattern" => "x"}, c)
    end
  end

  describe "allow/ask/deny in build mode" do
    test "allow returns :allow" do
      c = ctx("build", %{"bash" => "allow"})
      assert :allow = Scott.Permissions.allowed?("bash", %{"cmd" => "echo hi"}, c)
    end

    test "deny returns {:deny, reason}" do
      c = ctx("build", %{"bash" => "deny"})
      assert {:deny, reason} = Scott.Permissions.allowed?("bash", %{"cmd" => "echo hi"}, c)
      assert reason =~ "denied by config"
      assert reason =~ "bash"
    end

    test "ask uses approver :allow" do
      c = ctx("build", %{"bash" => "ask"}, fn _tool, _args -> :allow end)
      assert :allow = Scott.Permissions.allowed?("bash", %{"cmd" => "echo hi"}, c)
    end

    test "ask uses approver deny reason" do
      c = ctx("build", %{"bash" => "ask"}, fn _tool, _args -> {:deny, "nope"} end)
      assert {:deny, "nope"} = Scott.Permissions.allowed?("bash", %{"cmd" => "echo hi"}, c)
    end

    test "ask without approver denies" do
      c = ctx("build", %{"bash" => "ask"}, nil)
      assert {:deny, reason} = Scott.Permissions.allowed?("bash", %{"cmd" => "echo hi"}, c)
      assert reason =~ "no approver"
    end
  end
end
