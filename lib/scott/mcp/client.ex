defmodule Scott.MCP.Client do
  @moduledoc false

  use GenServer

  @type server_config :: %{
          command: String.t(),
          args: [String.t()],
          enabled: boolean()
        }

  @doc """
  Starts the MCP client. Servers persisted in ~/.config/scott/mcp.json are
  lazily connected on first use.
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

    {:ok, %{servers: servers}}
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
end
