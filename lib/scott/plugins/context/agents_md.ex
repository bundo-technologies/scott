defmodule Scott.Plugins.Context.AgentsMd do
  @behaviour Scott.Plugin

  @impl Scott.Plugin
  def manifest, do: %{name: "agents_md", version: "0.1.0", capabilities: [:context]}

  def load(cwd), do: Scott.Project.Context.load(cwd)
end
