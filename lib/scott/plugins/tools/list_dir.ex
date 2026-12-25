defmodule Scott.Plugins.Tools.ListDir do
  @behaviour Scott.Plugin

  @impl Scott.Plugin
  def manifest, do: %{name: "list_dir", version: "0.1.0", capabilities: [:tool]}

  def spec, do: Scott.Tools.ListDir.spec()
  def execute(args, ctx), do: Scott.Tools.ListDir.execute(args, ctx)
end
