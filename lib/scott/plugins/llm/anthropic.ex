defmodule Scott.Plugins.LLM.Anthropic do
  @behaviour Scott.Plugin
  @behaviour Scott.LLM.Provider

  @impl Scott.Plugin
  def manifest, do: %{name: "anthropic", version: "0.1.0", capabilities: [:llm_provider]}

  @impl Scott.LLM.Provider
  def name, do: Scott.LLM.Anthropic.name()

  @impl Scott.LLM.Provider
  def complete(request, opts), do: Scott.LLM.Anthropic.complete(request, opts)
end
