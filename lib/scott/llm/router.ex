defmodule Scott.LLM.Router do
  @moduledoc false

  def complete(request, opts \\ []) do
    config = Keyword.fetch!(opts, :config)
    provider = request[:provider] || Scott.Config.provider(config)

    mod =
      case Keyword.get(opts, :provider_module) do
        nil -> resolve_provider(provider)
        mod -> mod
      end

    case mod do
      {:error, _} = err -> err
      mod -> mod.complete(request, Keyword.put(opts, :config, config))
    end
  end

  defp resolve_provider(provider) do
    plugin = if Process.whereis(Scott.Plugin.Registry), do: Scott.Plugin.Registry.lookup(:llm_provider, normalize_provider(provider)), else: :error
    case plugin do
      {:ok, mod} -> mod
      _ ->
        case provider do
          "anthropic" -> Scott.LLM.Anthropic
          "openai" -> Scott.LLM.OpenAICompat
          "openai_compat" -> Scott.LLM.OpenAICompat
          other -> {:error, {:unknown_provider, other}}
        end
    end
  rescue
    _ -> case provider do
      "anthropic" -> Scott.LLM.Anthropic
      "openai" -> Scott.LLM.OpenAICompat
      "openai_compat" -> Scott.LLM.OpenAICompat
      other -> {:error, {:unknown_provider, other}}
    end
  end

  defp normalize_provider("openai"), do: "openai_compat"
  defp normalize_provider("openai_compat"), do: "openai_compat"
  defp normalize_provider(name), do: name
end
