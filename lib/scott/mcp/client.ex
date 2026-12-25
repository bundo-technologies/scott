defmodule Scott.MCP.Client do
  @moduledoc false

  use GenServer

  @type server_config :: %{
          command: String.t(),
          args: [String.t()],
          enabled: boolean()
        }

  @type tool_spec :: %{
          name: String.t(),
          description: String.t(),
          input_schema: map()
        }

  @doc """
  Starts the MCP client. Servers persisted in ~/.config/scott/mcp.json are
  lazily connected on first use. Tools are discovered on boot and cached.
  """
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc """
  Adds and connects to an MCP server. Persisted to mcp.json.
  """
  def add_server(name, command, args \\ []) do
    GenServer.call(__MODULE__, {:add_server, name, command, args}, 15_000)
  end

  @doc """
  Removes and disconnects an MCP server. Removed from mcp.json.
  """
  def remove_server(name) do
    GenServer.call(__MODULE__, {:remove_server, name}, 5_000)
  end

  @doc """
  Lists configured MCP server names.
  """
  def list_servers do
    GenServer.call(__MODULE__, :list_servers, 5_000)
  end

  @doc """
  Lists available tools from an MCP server.
  """
  def list_tools(name, timeout \\ 10_000) do
    ensure_server(name)
    Scott.MCP.Server.list_tools(name, timeout)
  end

  @doc """
  Discovers tools from all configured MCP servers and returns specs.
  """
  def discover_all_tools do
    GenServer.call(__MODULE__, :discover_all_tools, 15_000)
  end

  @doc """
  Returns all discovered MCP tool specs formatted as Scott tool specs.
  """
  def tool_specs do
    GenServer.call(__MODULE__, :tool_specs, 5_000)
  end

  @doc """
  Returns discovered tools for a given server name.
  """
  def server_tools(name) do
    GenServer.call(__MODULE__, {:server_tools, name}, 5_000)
  end

  @doc """
  Calls a tool on an MCP server.
  """
  def call_tool(name, tool_name, arguments, timeout \\ 30_000) do
    ensure_server(name)
    Scott.MCP.Server.call_tool(name, tool_name, arguments, timeout)
  end

  @impl true
  def init(_opts) do
    config = Scott.Config.load_mcp_config()
    servers = Map.get(config, "servers") || %{}

    {:ok, %{servers: servers, discovered: %{}}}
  end

  @impl true
  def handle_call({:add_server, name, command, args}, _from, state) do
    config = Scott.Config.load_mcp_config()
    servers = Map.get(config, "servers") || %{}

    updated =
      Map.put(servers, name, %{"command" => command, "args" => args, "enabled" => true})

    case Scott.Config.save_mcp_config(Map.put(config, "servers", updated)) do
      :ok ->
        {:reply, {:ok, name},
         %{state | servers: Map.put(state.servers, name, %{command: command, args: args})}}

      {:error, _} ->
        {:reply, {:error, :config_write_failed}, state}
    end
  end

  def handle_call({:remove_server, name}, _from, state) do
    config = Scott.Config.load_mcp_config()
    servers = Map.get(config, "servers") || %{}
    updated = Map.delete(servers, name)

    case Scott.Config.save_mcp_config(Map.put(config, "servers", updated)) do
      :ok ->
        {:reply, {:ok, name}, %{state | servers: Map.delete(state.servers, name)}}

      {:error, _} ->
        {:reply, {:ok, name}, state}
    end
  end

  def handle_call(:list_servers, _from, state) do
    {:reply, Map.keys(state.servers) |> Enum.sort(), state}
  end

  def handle_call(:discover_all_tools, _from, state) do
    config = Scott.Config.load_mcp_config()
    servers = Map.get(config, "servers") || %{}

    new_state =
      Enum.reduce(servers, %{state | discovered: %{}}, fn {name, cfg}, acc ->
        case Map.get(cfg, "enabled") do
          true ->
            tools = do_discover_tools(name, cfg)
            %{acc | discovered: Map.put(acc.discovered, name, tools)}

          _ ->
            acc
        end
      end)

    {:reply, {:ok, Map.values(new_state.discovered) |> List.flatten()}, new_state}
  end

  def handle_call(:tool_specs, _from, state) do
    specs =
      state.discovered
      |> Map.values()
      |> List.flatten()
      |> Enum.map(&mcp_tool_spec/1)

    {:reply, {:ok, specs}, state}
  end

  def handle_call({:server_tools, name}, _from, state) do
    case Map.get(state.discovered, name) do
      nil ->
        tools = do_discover_tools(name, Map.get(state.servers, name) || %{})
        new_state = %{state | discovered: Map.put(state.discovered, name, tools)}
        {:reply, {:ok, tools}, new_state}

      tools ->
        {:reply, {:ok, tools}, state}
    end
  end

  def handle_call(_request, _from, state), do: {:reply, {:error, :unknown_request}, state}

  defp ensure_server(name) do
    case :global.whereis_name({:mcp_server, name}) do
      :undefined ->
        config = Scott.Config.load_mcp_config()
        servers = Map.get(config, "servers") || %{}

        case Map.get(servers, name) do
          %{"command" => command, "args" => args} when is_list(args) ->
            case Scott.MCP.Server.start_link(name, command, args) do
              {:ok, _} -> :ok
              {:error, _} -> :ok
            end

          _ ->
            :ok
        end

      _pid ->
        :ok
    end
  end

  defp do_discover_tools(name, _cfg) do
    ensure_server(name)

    case Scott.MCP.Server.list_tools(name, 10_000) do
      {:ok, tools} when is_list(tools) ->
        Enum.map(tools, fn t ->
          %{
            "server" => name,
            "name" => Map.get(t, "name") || Map.get(t, :name) || "unknown",
            "description" => Map.get(t, "description") || Map.get(t, :description) || "",
            "input_schema" => Map.get(t, "inputSchema") || Map.get(t, :input_schema) || %{}
          }
        end)

      {:error, _} ->
        []
    end
  end

  defp mcp_tool_spec(tool) do
    server = tool["server"] || tool[:server]
    mcp_name = tool["name"] || tool[:name] || "unknown"
    description = tool["description"] || tool[:description] || ""
    input_schema = tool["input_schema"] || tool[:input_schema] || %{}

    %{
      name: "mcp__#{server}__#{mcp_name}",
      description: description,
      input_schema: input_schema
    }
  end
end
