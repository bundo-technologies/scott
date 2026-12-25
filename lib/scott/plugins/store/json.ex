defmodule Scott.Plugins.Store.Json do
  @behaviour Scott.Plugin

  @impl Scott.Plugin
  def manifest, do: %{name: "json", version: "0.1.0", capabilities: [:store]}

  def save(cwd, id, meta, messages), do: Scott.Session.StoreJSON.save(cwd, id, meta, messages)
  def load(cwd, id), do: Scott.Session.StoreJSON.load(cwd, id)
  def list(cwd), do: Scott.Session.StoreJSON.list(cwd)
end
