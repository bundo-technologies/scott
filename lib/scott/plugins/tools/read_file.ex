defmodule Scott.Plugins.Tools.ReadFile do
  @behaviour Scott.Plugin

  @impl Scott.Plugin
  def manifest, do: %{name: "read_file", version: "0.1.0", capabilities: [:tool]}

  def spec, do: Scott.Tools.ReadFile.spec()
  def execute(args, ctx), do: Scott.Tools.ReadFile.execute(args, ctx)
end
