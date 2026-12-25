defmodule Scott.Plugins.Tools.EditFile do
  @behaviour Scott.Plugin

  @impl Scott.Plugin
  def manifest, do: %{name: "edit_file", version: "0.1.0", capabilities: [:tool]}

  def spec, do: Scott.Tools.EditFile.spec()
  def execute(args, ctx), do: Scott.Tools.EditFile.execute(args, ctx)
end
