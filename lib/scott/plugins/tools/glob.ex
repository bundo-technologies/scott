defmodule Scott.Plugins.Tools.Glob do
  @behaviour Scott.Plugin

  @impl Scott.Plugin
  def manifest, do: %{name: "glob", version: "0.1.0", capabilities: [:tool]}

  def spec, do: Scott.Tools.Glob.spec()
  def execute(args, ctx), do: Scott.Tools.Glob.execute(args, ctx)
end
