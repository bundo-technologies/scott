defmodule Scott.MCP.Server do
  @moduledoc false

  use GenServer

  @type state :: %{
          name: String.t(),
          command: String.t(),
          args: [String.t()],
          port: port(),
          next_id: non_neg_integer(),
          pending: %{non_neg_integer() => {pid(), reference()}},
          tools: [map()],
          initialized: boolean()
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
      case Port.open({:spawn, command_string(command, args)}, [:binary, :stream]) do
        {:ok, port} -> port
        {:error, reason} -> {:stop, reason}
      end

    state = %{
      name: name,
      command: command,
      args: args,
      port: port,
      next_id: 1,
      pending: %{},
      tools: [],
      initialized: false
    }

    Process.flag(:trap_exit, true)
    {:ok, state}
  end

  @impl true
  def handle_call({:list_tools}, _from, state) do
    state = ensure_initialized(state)

    if state.initialized do
      {:reply, {:ok, state.tools}, state}
    else
      {:reply, {:error, "MCP server not initialized"}, state}
    end
  end

  def handle_call({:call_tool, tool_name, arguments}, _from, state) do
    state = ensure_initialized(state)

    if not state.initialized do
      {:reply, {:error, "MCP server not initialized"}, state}
    else
      id = state.next_id
      ref = make_ref()

      payload = %{
        "jsonrpc" => "2.0",
        "id" => id,
        "method" => "tools/call",
        "params" => %{"name" => tool_name, "arguments" => arguments || %{}}
      }

      state =
        %{
          state
          | next_id: id + 1,
            pending: Map.put(state.pending, id, {self(), ref})
        }

      send_request(state.port, payload)

      {:reply, await_response(ref, 30_000), %{state | pending: state.pending}}
    end
  end

  @impl true
  def handle_info({:data, port, data}, state) when port == state.port do
    lines = String.split(data, "\n") |> Enum.reject(&(&1 == ""))

    Enum.each(lines, fn line ->
      case JSON.decode(line) do
        {:ok, response} -> handle_response(state, response)
        :error -> :ok
      end
    end)

    {:noreply, state}
  end

  def handle_info({:exit, port, _reason}, state) when port == state.port do
    {:stop, :normal, state}
  end

  def handle_info({:EXIT, port, _reason}, state) when port == state.port do
    {:stop, :normal, state}
  end

  def handle_info({:PORT, port, {:exit_status, _status}}, state) when port == state.port do
    {:stop, :normal, state}
  end

  def handle_info(_info, state), do: {:noreply, state}

  @impl true
  def terminate(_reason, state) do
    Port.close(state.port)
    :ok
  end

  # Internal

  defp ensure_initialized(state) do
    if state.initialized, do: state, else: do_initialize(state)
  end

  defp do_initialize(state) do
    payload = %{
      "jsonrpc" => "2.0",
      "id" => state.next_id,
      "method" => "initialize",
      "params" => %{
        "protocolVersion" => "2024-11-05",
        "capabilities" => %{"roots" => %{"listChanged" => false}, "sampling" => %{}},
        "clientInfo" => %{"name" => "scott", "version" => "0.1.0"}
      }
    }

    id = state.next_id
    ref = make_ref()

    state =
      %{
        state
        | next_id: id + 1,
          pending: Map.put(state.pending, id, {self(), ref})
      }

    send_request(state.port, payload)

    case await_response(ref, 10_000) do
      {:ok, %{"result" => _result}} ->
        state = %{state | initialized: true}

        # List tools after initialize.
        case do_list_tools(state) do
          {:ok, tools} -> {:ok, %{state | tools: tools}}
          {:error, _} -> {:ok, state}
        end

      {:error, _} ->
        {:ok, state}
    end
  end

  defp do_list_tools(state) do
    id = state.next_id
    ref = make_ref()
    payload = %{"jsonrpc" => "2.0", "id" => id, "method" => "tools/list", "params" => %{}}

    state =
      %{
        state
        | next_id: id + 1,
          pending: Map.put(state.pending, id, {self(), ref})
      }

    send_request(state.port, payload)

    case await_response(ref, 10_000) do
      {:ok, %{"result" => %{"tools" => tools}}} when is_list(tools) ->
        {:ok, tools}

      _ ->
        {:error, :no_tools}
    end
  end

  defp handle_response(state, %{"id" => id} = response) do
    case Map.fetch(state.pending, id) do
      {:ok, {caller, ref}} ->
        send(caller, {ref, response})
        %{state | pending: Map.delete(state.pending, id)}

      :error ->
        state
    end
  end

  defp handle_response(state, _response), do: state

  defp command_string(command, args) do
    [command | args] |> Enum.join(" ")
  end

  defp send_request(port, payload) do
    line = JSON.encode!(payload) <> "\n"
    Port.send(port, {:data, line})
  end

  defp await_response(ref, timeout) do
    receive do
      {^ref, %{"error" => error}} ->
        {:error, error}

      {^ref, %{"result" => result}} ->
        {:ok, %{"result" => result}}

      {^ref, response} ->
        {:ok, response}
    after
      timeout ->
        {:error, :timeout}
    end
  end
end
