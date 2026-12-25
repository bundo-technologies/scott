defmodule Scott.Project.Context do
  @moduledoc false

  @names ["AGENTS.md", "SCOTT.md"]

  def load(cwd) do
    %{
      cwd: cwd,
      instructions: instructions(cwd)
    }
  end

  def instructions(cwd) do
    cwd
    |> ancestors()
    |> Enum.reverse()
    |> Enum.flat_map(fn dir ->
      Enum.flat_map(@names, fn name ->
        path = Path.join(dir, name)

        case File.read(path) do
          {:ok, content} -> ["# Instructions from #{path}\n\n#{content}"]
          _ -> []
        end
      end)
    end)
    |> Enum.join("\n\n---\n\n")
  end

  defp ancestors(dir) do
    dir = Path.expand(dir)
    parts = Path.split(dir)

    1..length(parts)
    |> Enum.map(fn n -> parts |> Enum.take(n) |> Path.join() end)
  end

  def resolve do
    case safe_lookup(:context, "agents_md") do
      {:ok, mod} -> mod
      _ -> __MODULE__
    end
  end

  defp safe_lookup(capability, name) do
    if Process.whereis(Scott.Plugin.Registry) do
      Scott.Plugin.Registry.lookup(capability, name)
    else
      :error
    end
  rescue
    _ -> :error
  end
end
