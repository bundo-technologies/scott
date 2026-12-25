defmodule Scott.Plugin.Registry do
  use GenServer

  def start_link(_opts \\ []) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def register(capability, name, module) when is_atom(capability) and is_binary(name) and is_atom(module) do
    GenServer.call(__MODULE__, {:register, capability, name, module})
  end

  def lookup(capability, name) do
    GenServer.call(__MODULE__, {:lookup, capability, name})
  end

  def list(capability) do
    GenServer.call(__MODULE__, {:list, capability})
  end

  @impl true
  def init(_) do
    {:ok, %{}}
  end

  @impl true
  def handle_call({:register, capability, name, module}, _from, state) do
    key = {capability, name}
    {:reply, :ok, Map.put(state, key, module)}
  end

  def handle_call({:lookup, capability, name}, _from, state) do
    {:reply, Map.fetch(state, {capability, name}), state}
  end

  def handle_call({:list, capability}, _from, state) do
    items =
      state
      |> Enum.filter(fn {{cap, _name}, _mod} -> cap == capability end)
      |> Enum.map(fn {{_cap, name}, mod} -> %{name: name, module: mod} end)
      |> Enum.sort_by(& &1.name)

    {:reply, items, state}
  end
end
