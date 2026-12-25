defmodule Scott.Plugins.UI.Repl do
  @behaviour Scott.Plugin

  @impl Scott.Plugin
  def manifest, do: %{name: "ui.repl", version: "0.1.0", capabilities: [:ui], builtin: true}
end
