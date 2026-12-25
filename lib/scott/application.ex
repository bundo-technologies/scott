defmodule Scott.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      Scott.Plugin.Registry,
      Scott.Plugin.Manager
    ]

    opts = [strategy: :one_for_one, name: Scott.Supervisor]
    Supervisor.start_link(children, opts)
  end
end
