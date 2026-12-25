defmodule Scott.LLM.Router do
  @moduledoc false

  def complete(request, opts \\ []) do
    config = Keyword.fetch!(opts, :config)
    provider = request[:provider] || Scott.Config.provider(config)

    mod =
      case provider do
        "anthropic" -> Scott.LLM.Anthropic
        "openai" -> Scott.LLM.OpenAICompat
        "openai_compat" -> Scott.LLM.OpenAICompat
        other -> {:error, {:unknown_provider, other}}
      end

    case mod do
      {:error, _} = err -> err
      mod -> mod.complete(request, Keyword.put(opts, :config, config))
    end
  end
end
