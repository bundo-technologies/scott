defmodule Scott.ToolsEditStoreTest do
  use ExUnit.Case, async: true

  test "edit_file replaces exact string" do
    dir = tmp()
    path = Path.join(dir, "a.txt")
    File.write!(path, "hello world\n")
    ctx = %{cwd: dir, config: Scott.Config.load(dir), mode: "build", approver: fn _, _ -> :allow end}

    assert {:ok, _} = Scott.Tools.EditFile.execute(%{"path" => "a.txt", "old_string" => "world", "new_string" => "scott"}, ctx)
    assert File.read!(path) == "hello scott\n"
  end

  test "edit_file fails when string missing" do
    dir = tmp()
    path = Path.join(dir, "a.txt")
    File.write!(path, "hello\n")
    ctx = %{cwd: dir, config: Scott.Config.load(dir), mode: "build", approver: fn _, _ -> :allow end}

    assert {:error, msg} = Scott.Tools.EditFile.execute(%{"path" => "a.txt", "old_string" => "nope", "new_string" => "x"}, ctx)
    assert msg =~ "not found"
  end

  test "store saves and loads session" do
    dir = tmp()
    :ok = Scott.Session.StoreJSON.save(dir, "ses_1", %{"id" => "ses_1"}, [%{"role" => "user", "content" => "hi"}])
    assert {:ok, loaded} = Scott.Session.StoreJSON.load(dir, "ses_1")
    assert loaded.meta["id"] == "ses_1"
    assert hd(loaded.messages)["content"] == "hi"
  end

  defp tmp do
    dir = Path.join(System.tmp_dir!(), "scott-test-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    dir
  end
end
