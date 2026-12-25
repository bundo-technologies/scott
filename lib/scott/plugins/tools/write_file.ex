defmodule Scott.Plugins.Tools.WriteFile do
  @behaviour Scott.Plugin

  @impl Scott.Plugin
  def manifest, do: %{name: "write_file", version: "0.1.0", capabilities: [:tool]}

  def spec, do: Scott.Tools.WriteFile.spec()
  def execute(args, ctx), do: Scott.Tools.WriteFile.execute(args, ctx)
end
