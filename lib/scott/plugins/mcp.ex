defmodule Scott.Plugins.MCP do
  @moduledoc false
  @behaviour Scott.Plugin

  @impl Scott.Plugin
  def manifest, do: %{name: "mcp", version: "0.1.0", capabilities: [:tool]}

  @impl Scott.Plugin
  def spec,
    do: %{
      name: "mcp",
      description:
        "Call a tool on an MCP server. Provide tool_name (the MCP tool to invoke) and arguments (a JSON object).",
      input_schema: %{
        "type" => "object",
        "properties" => %{
          "tool_name" => %{"type" => "string", "description" => "Name of the MCP tool to call"},
          "arguments" => %{
            "type" => "object",
            "description" => "Arguments to pass to the MCP tool"
          }
        },
        "required" => ["tool_name"]
      }
    }

  @impl Scott.Plugin
  def execute(args, _ctx) do
    tool_name = args["tool_name"] || args[:tool_name]
    arguments = args["arguments"] || args[:arguments] || %{}

    if is_nil(tool_name) do
      {:error, "mcp tool requires a tool_name argument"}
    else
      case Scott.MCP.Client.call_tool("default", tool_name, arguments) do
        {:ok, result} -> {:ok, result}
        {:error, reason} -> {:error, reason}
      end
    end
  end
end
