defmodule Scott.Tools.Diff do
  @moduledoc false

  def unified(old, new, path \\ "file") do
    old_file = tmp("old")
    new_file = tmp("new")
    File.write!(old_file, old)
    File.write!(new_file, new)

    {out, _code} = System.cmd("diff", ["-u", "--label", "a/#{path}", "--label", "b/#{path}", old_file, new_file], stderr_to_stdout: true)
    File.rm(old_file)
    File.rm(new_file)
    case out do
      "" -> "(no changes)"
      _ -> out
    end
  rescue
    _ -> fallback(old, new)
  end

  def preview_edit(path, old_string, new_string) do
    case File.read(path) do
      {:ok, content} ->
        if String.contains?(content, old_string) do
          new_content = String.replace(content, old_string, new_string)
          unified(content, new_content, path)
        else
          "old_string not found in #{path}"
        end
      _ -> "file not found: #{path}"
    end
  end

  def preview_write(path, new_content) do
    old = case File.read(path) do
      {:ok, content} -> content
      _ -> ""
    end
    unified(old, new_content, path)
  end

  defp tmp(name) do
    Path.join(System.tmp_dir!(), "scott-#{name}-#{System.unique_integer([:positive])}")
  end

  defp fallback(_old, new) do
    "--- old\n+++ new\n" <> String.slice(new, 0, 4000) <> if(String.length(new) > 4000, do: "\n...(truncated)", else: "")
  end
end
