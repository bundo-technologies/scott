defmodule Scott.Plugins.LLM.OpenAICompat do
  @behaviour Scott.Plugin
  @behaviour Scott.LLM.Provider

  @impl Scott.Plugin
  def manifest, do: %{name: "openai_compat", version: "0.1.0", capabilities: [:llm_provider]}

  @impl Scott.LLM.Provider
  def name, do: Scott.LLM.OpenAICompat.name()

  @impl Scott.LLM.Provider
  def complete(request, opts), do: Scott.LLM.OpenAICompat.complete(request, opts)
end
