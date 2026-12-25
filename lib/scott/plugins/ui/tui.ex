defmodule Scott.Plugins.UI.Tui do
  @behaviour Scott.Plugin

  @impl Scott.Plugin
  def manifest, do: %{name: "ui.tui", version: "0.1.0", capabilities: [:ui], builtin: true}
end
