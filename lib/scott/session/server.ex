defmodule Scott.Session.Server do
  use GenServer

  defstruct [:id, :cwd, :config, :mode, :model, :provider, :messages, :subscribers, :approver]

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts)
  def start(opts), do: GenServer.start(__MODULE__, opts)

  def submit(pid, text), do: GenServer.call(pid, {:submit, text}, :infinity)
  def state(pid), do: GenServer.call(pid, :state)
  def subscribe(pid, subscriber), do: GenServer.call(pid, {:subscribe, subscriber})

  @impl true
  def init(opts) do
    cwd = Keyword.get(opts, :cwd, File.cwd!())
    config = Keyword.get(opts, :config, Scott.Config.load(cwd))

    state = %__MODULE__{
      id: Keyword.get(opts, :id, new_id()),
      cwd: cwd,
      config: config,
      mode: Keyword.get(opts, :mode, Scott.Config.mode(config)),
      model: Keyword.get(opts, :model, Scott.Config.model(config)),
      provider: Keyword.get(opts, :provider, Scott.Config.provider(config)),
      messages: Keyword.get(opts, :messages, []),
      subscribers: [],
      approver: Keyword.get(opts, :approver)
    }

    {:ok, state}
  end

  @impl true
  def handle_call({:subscribe, pid}, _from, state) do
    {:reply, :ok, %{state | subscribers: [pid | state.subscribers]}}
  end

  def handle_call(:state, _from, state), do: {:reply, state, state}

  def handle_call({:submit, text}, _from, state) do
    user = Scott.LLM.Message.user(text)
    messages = state.messages ++ [user]
    emit(state, %{type: :user, content: text})

    result =
      Scott.Agent.Loop.run(messages,
        config: state.config,
        cwd: state.cwd,
        mode: state.mode,
        model: state.model,
        provider: state.provider,
        approver: state.approver,
        on_event: fn event -> emit(state, event) end
      )

    case result do
      {:ok, new_messages, resp} ->
        state = %{state | messages: drop_system(new_messages)}
        save(state)
        {:reply, {:ok, resp}, state}

      {:error, err} ->
        state = %{state | messages: messages}
        save(state)
        {:reply, {:error, err}, state}
    end
  end

  defp emit(state, event) do
    Enum.each(state.subscribers, fn pid -> send(pid, {:scott_event, state.id, event}) end)
  end

  defp save(state) do
    meta = %{
      id: state.id,
      cwd: state.cwd,
      mode: state.mode,
      model: state.model,
      provider: state.provider,
      updated_at: DateTime.utc_now() |> DateTime.to_iso8601()
    }

    store_module().save(state.cwd, state.id, meta, state.messages)
  rescue
    _ -> :ok
  end

  defp drop_system(messages),
    do: Enum.reject(messages, fn m -> (m[:role] || m["role"]) == "system" end)

  defp store_module do
    case safe_lookup(:store, "json") do
      {:ok, mod} -> mod
      _ -> Scott.Session.StoreJSON
    end
  end

  defp safe_lookup(capability, name) do
    if Process.whereis(Scott.Plugin.Registry) do
      Scott.Plugin.Registry.lookup(capability, name)
    else
      :error
    end
  rescue
    _ -> :error
  end

  def new_id do
    "ses_" <> (:crypto.strong_rand_bytes(8) |> Base.url_encode64(padding: false))
  end
end
