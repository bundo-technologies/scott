defmodule Scott.Plugin.Registry do
  use GenServer

  def start_link(_opts \\ []) do
    GenServer.start_link(__MODULE__, %{mods: %{}, user_plugins: %{}}, name: __MODULE__)
  end

  def register(capability, name, module)
      when is_atom(capability) and is_binary(name) and is_atom(module) do
    GenServer.call(__MODULE__, {:register, capability, name, module})
  end

  def lookup(capability, name) do
    GenServer.call(__MODULE__, {:lookup, capability, name})
  end

  def list(capability) do
    GenServer.call(__MODULE__, {:list, capability})
  end

  def clear_modules do
    GenServer.call(__MODULE__, :clear_modules)
  end

  def put_user_plugins(map) when is_map(map) do
    GenServer.call(__MODULE__, {:put_user_plugins, map})
  end

  def user_plugins do
    GenServer.call(__MODULE__, :user_plugins)
  end

  @impl true
  def init(_) do
    {:ok, %{mods: %{}, user_plugins: %{}}}
  end

  @impl true
  def handle_call({:register, capability, name, module}, _from, state) do
    key = {capability, name}
    {:reply, :ok, put_in(state, [:mods, key], module)}
  end

  def handle_call({:lookup, capability, name}, _from, state) do
    {:reply, Map.fetch(state.mods, {capability, name}), state}
  end

  def handle_call({:list, capability}, _from, state) do
    items =
      state.mods
      |> Enum.filter(fn {{cap, _name}, _mod} -> cap == capability end)
      |> Enum.map(fn {{_cap, name}, mod} -> %{name: name, module: mod} end)
      |> Enum.sort_by(& &1.name)

    {:reply, items, state}
  end

  def handle_call(:clear_modules, _from, state) do
    {:reply, :ok, %{state | mods: %{}}}
  end

  def handle_call({:put_user_plugins, map}, _from, state) do
    {:reply, :ok, %{state | user_plugins: map}}
  end

  def handle_call(:user_plugins, _from, state) do
    {:reply, state.user_plugins, state}
  end
end
