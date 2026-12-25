defmodule Scott.Plugins.UI.CLI do
  @behaviour Scott.Plugin

  @impl Scott.Plugin
  def manifest, do: %{name: "ui.cli", version: "0.1.0", capabilities: [:ui], builtin: true}
end
