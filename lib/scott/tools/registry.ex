defmodule Scott.Tools.Registry do
  @moduledoc false

  @builtin [
    Scott.Tools.ReadFile,
    Scott.Tools.ListDir,
    Scott.Tools.Glob,
    Scott.Tools.Grep,
    Scott.Tools.WriteFile,
    Scott.Tools.EditFile,
    Scott.Tools.Bash
  ]

  def specs, do: Enum.map(modules(), & &1.spec())

  def specs_for_mode("plan") do
    allowed = MapSet.new(~w(read_file list_dir glob grep))
    Enum.filter(specs(), fn s -> MapSet.member?(allowed, s.name) end)
  end

  def specs_for_mode(_), do: specs()

  def execute(name, args, ctx) do
    case Enum.find(modules(), fn t -> t.spec().name == name end) do
      nil -> {:error, "unknown tool: #{name}"}
      tool ->
        case Scott.Permissions.allowed?(name, args, ctx) do
          :allow -> tool.execute(args || %{}, ctx)
          {:deny, reason} -> {:error, reason}
        end
    end
  end

  defp modules do
    case plugin_modules() do
      [] -> @builtin
      mods -> mods
    end
  end

  defp plugin_modules do
    if Process.whereis(Scott.Plugin.Registry) do
      Scott.Plugin.Registry.list(:tool)
      |> Enum.map(& &1.module)
    else
      []
    end
  rescue
    _ -> []
  end
end
