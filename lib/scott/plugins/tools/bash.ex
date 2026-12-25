defmodule Scott.Plugins.Tools.Bash do
  @behaviour Scott.Plugin

  @impl Scott.Plugin
  def manifest, do: %{name: "bash", version: "0.1.0", capabilities: [:tool]}

  def spec, do: Scott.Tools.Bash.spec()
  def execute(args, ctx), do: Scott.Tools.Bash.execute(args, ctx)
end
