defmodule Scott.MCP.Server do
  @moduledoc false

  use GenServer

  @type state :: %{
          name: String.t(),
          command: String.t(),
          args: [String.t()],
          port: port(),
          buffer: String.t(),
          initialized: boolean(),
          tools: [map()]
        }

  def start_link(name, command, args) do
    GenServer.start_link(__MODULE__, {name, command, args}, name: {:global, {:mcp_server, name}})
  end

  def list_tools(name, timeout \\ 10_000) do
    GenServer.call({:global, {:mcp_server, name}}, {:list_tools}, timeout)
  end

  def call_tool(name, tool_name, arguments, timeout \\ 30_000) do
    GenServer.call({:global, {:mcp_server, name}}, {:call_tool, tool_name, arguments}, timeout)
  end

  def stop(name) do
    GenServer.stop({:global, {:mcp_server, name}})
  end

  @impl true
  def init({name, command, args}) do
    port =
      case :erlang.open_port({:spawn, command_string(command, args)}, [:binary, :stream]) do
        {:ok, p} -> p
        p when is_port(p) -> p
        {:error, reason} -> {:stop, reason}
      end

    state = %{
      name: name,
      command: command,
      args: args,
      port: port,
      buffer: "",
      initialized: false,
      tools: []
    }

    # Initialize handshake (best effort, non-fatal)
    case do_rpc(
           port,
           "initialize",
           %{
             "protocolVersion" => "2024-11-05",
             "capabilities" => %{"roots" => %{"listChanged" => false}},
             "clientInfo" => %{"name" => "scott", "version" => "0.1.0"}
           },
           10_000
         ) do
      {:ok, _} ->
        %{state | initialized: true}

      {:error, _} ->
        state
    end
    |> then(&{:ok, &1})
  end

  @impl true
  def handle_call({:list_tools}, _from, state) do
    if not state.initialized do
      {:reply, {:error, "MCP server not initialized"}, state}
    else
      case do_rpc(state.port, "tools/list", %{}, 10_000) do
        {:ok, %{"tools" => tools}} when is_list(tools) ->
          {:reply, {:ok, tools}, %{state | tools: tools}}

        {:ok, _} ->
          {:reply, {:ok, []}, state}

        {:error, reason} ->
          {:reply, {:error, reason}, state}
      end
    end
  end

  @impl true
  def handle_call({:call_tool, tool_name, arguments}, _from, state) do
    if not state.initialized do
      {:reply, {:error, "MCP server not initialized"}, state}
    else
      case do_rpc(
             state.port,
             "tools/call",
             %{"name" => tool_name, "arguments" => arguments || %{}},
             30_000
           ) do
        {:ok, result} ->
          {:reply, {:ok, result}, state}

        {:error, reason} ->
          {:reply, {:error, reason}, state}
      end
    end
  end

  @impl true
  def handle_info(_info, state), do: {:noreply, state}

  @impl true
  def terminate(_reason, state) do
    :erlang.port_close(state.port)
    :ok
  end

  # Internal

  defp do_rpc(port, method, params, timeout) do
    id = :erlang.unique_integer([:positive])

    payload =
      JSON.encode!(%{
        "jsonrpc" => "2.0",
        "id" => id,
        "method" => method,
        "params" => params
      }) <> "\n"

    :erlang.port_command(port, payload)

    receive do
      {^port, {:data, data}} ->
        responses = parse_responses(data)

        case Enum.find(responses, fn
               %{"id" => ^id} -> true
               _ -> false
             end) do
          nil ->
            {:error, :no_response}

          %{"error" => error} ->
            {:error, error}

          %{"result" => result} ->
            {:ok, result}

          response ->
            {:ok, response}
        end
    after
      timeout ->
        {:error, :timeout}
    end
  end

  defp parse_responses(data) do
    data
    |> String.split("\n")
    |> Enum.reject(&(&1 == ""))
    |> Enum.map(fn line ->
      case JSON.decode(line) do
        {:ok, resp} -> resp
        :error -> nil
      end
    end)
    |> Enum.reject(&is_nil/1)
  end

  defp command_string(command, args) do
    [command | args] |> Enum.join(" ")
  end
end
