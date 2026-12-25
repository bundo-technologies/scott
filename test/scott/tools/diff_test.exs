defmodule Scott.Tools.DiffTest do
  use ExUnit.Case, async: true

  alias Scott.Tools.Diff

  test "unified returns (no changes) for identical content" do
    assert Diff.unified("hello\n", "hello\n", "a.txt") == "(no changes)"
  end

  test "unified returns a diff for changed content" do
    out = Diff.unified("hello\n", "hello world\n", "a.txt")

    assert out =~ "a/a.txt"
    assert out =~ "b/a.txt"
    assert out =~ "-hello"
    assert out =~ "+hello world"
  end

  test "unified handles empty old content" do
    out = Diff.unified("", "line\n", "new.txt")
    assert out =~ "+line"
    assert out =~ "b/new.txt"
  end
end
