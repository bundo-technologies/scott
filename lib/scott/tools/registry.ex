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

  def specs, do: Enum.map(modules(), & &1.spec()) ++ mcp_specs()

  def specs_for_mode("plan") do
    allowed = MapSet.new(~w(read_file list_dir glob grep))
    Enum.filter(specs(), fn s -> MapSet.member?(allowed, s.name) end)
  end

  def specs_for_mode(_), do: specs()

  def execute(name, args, ctx) do
    case mcp_server_tool?(name) do
      {server, tool_name} ->
        mcp_args = Map.new(args, fn {k, v} -> {to_string(k), v} end)
        mcp_args = Map.put(mcp_args, "tool_name", tool_name)

        case Scott.Permissions.allowed?(name, mcp_args, ctx) do
          :allow -> Scott.MCP.Client.call_tool(server, tool_name, mcp_args)
          {:deny, reason} -> {:error, reason}
        end

      nil ->
        case Enum.find(modules(), fn t -> t.spec().name == name end) do
          nil ->
            # Fallback to MCP plugin: forward the tool name as `tool_name` in args.
            case find_mcp_module() do
              nil ->
                {:error, "unknown tool: #{name}"}

              mcp_mod ->
                mcp_args = Map.new(args, fn {k, v} -> {to_string(k), v} end)
                mcp_args = Map.put(mcp_args, "tool_name", name)

                case Scott.Permissions.allowed?(name, mcp_args, ctx) do
                  :allow -> mcp_mod.execute(mcp_args, ctx)
                  {:deny, reason} -> {:error, reason}
                end
            end

          tool ->
            case Scott.Permissions.allowed?(name, args, ctx) do
              :allow -> tool.execute(args || %{}, ctx)
              {:deny, reason} -> {:error, reason}
            end
        end
    end
  end

  defp mcp_server_tool?(name) when is_binary(name) do
    case String.split(name, "__", parts: 3) do
      ["mcp", server, tool_name] when is_binary(server) and is_binary(tool_name) ->
        {server, tool_name}

      _ ->
        nil
    end
  end

  defp mcp_server_tool?(_), do: nil

  defp mcp_specs do
    case Scott.MCP.Client.tool_specs() do
      {:ok, specs} -> specs
      {:error, _} -> []
      _ -> []
    end
  rescue
    _ -> []
  end

  defp find_mcp_module do
    case Enum.find(modules(), fn t -> t.spec().name == "mcp" end) do
      nil -> nil
      mod -> mod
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
