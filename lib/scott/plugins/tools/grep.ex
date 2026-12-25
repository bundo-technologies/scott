defmodule Scott.Plugins.Tools.Grep do
  @behaviour Scott.Plugin

  @impl Scott.Plugin
  def manifest, do: %{name: "grep", version: "0.1.0", capabilities: [:tool]}

  def spec, do: Scott.Tools.Grep.spec()
  def execute(args, ctx), do: Scott.Tools.Grep.execute(args, ctx)
end
