defmodule Scott.MCP.Server do
  @moduledoc false

  use GenServer

  @type state :: %{
          name: String.t(),
          command: String.t(),
          args: [String.t()]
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
    {:ok, %{name: name, command: command, args: args}}
  end

  @impl true
  def handle_call({:list_tools}, _from, state) do
    # Send initialize + tools/list in one process invocation.
    init_payload =
      JSON.encode!(%{
        "jsonrpc" => "2.0",
        "id" => 1,
        "method" => "initialize",
        "params" => %{"protocolVersion" => "2024-11-05", "capabilities" => %{}}
      })

    list_payload =
      JSON.encode!(%{
        "jsonrpc" => "2.0",
        "id" => 2,
        "method" => "tools/list",
        "params" => %{}
      })

    case System.cmd(state.command, state.args ++ [init_payload, list_payload],
           stderr_to_stdout: true
         ) do
      {output, 0} ->
        responses = parse_responses(output)

        case find_response(responses, 2) do
          {:ok, %{"result" => %{"tools" => tools}}} when is_list(tools) ->
            {:reply, {:ok, tools}, state}

          {:ok, _} ->
            {:reply, {:ok, []}, state}

          {:error, reason} ->
            {:reply, {:error, reason}, state}
        end

      {output, code} ->
        {:reply, {:error, "server exited with code #{code}: #{output}"}, state}

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  def handle_call({:call_tool, tool_name, arguments}, _from, state) do
    init_payload =
      JSON.encode!(%{
        "jsonrpc" => "2.0",
        "id" => 1,
        "method" => "initialize",
        "params" => %{"protocolVersion" => "2024-11-05", "capabilities" => %{}}
      })

    call_payload =
      JSON.encode!(%{
        "jsonrpc" => "2.0",
        "id" => 2,
        "method" => "tools/call",
        "params" => %{"name" => tool_name, "arguments" => arguments || %{}}
      })

    case System.cmd(state.command, state.args ++ [init_payload, call_payload],
           stderr_to_stdout: true
         ) do
      {output, 0} ->
        responses = parse_responses(output)

        case find_response(responses, 2) do
          {:ok, result} ->
            {:reply, {:ok, result}, state}

          {:error, reason} ->
            {:reply, {:error, reason}, state}
        end

      {output, code} ->
        {:reply, {:error, "server exited with code #{code}: #{output}"}, state}

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  def handle_info(_info, state), do: {:noreply, state}

  @impl true
  def terminate(_reason, state), do: :ok

  # Internal

  defp parse_responses(output) do
    output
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

  defp find_response(responses, id) do
    case Enum.find(responses, fn
           %{"id" => ^id} -> true
           _ -> false
         end) do
      nil -> {:error, "no response for id #{id}"}
      response -> {:ok, response}
    end
  end
end
