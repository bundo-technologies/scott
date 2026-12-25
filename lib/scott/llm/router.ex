defmodule Scott.LLM.Router do
  @moduledoc false

  def complete(request, opts \\ []) do
    config = Keyword.fetch!(opts, :config)
    provider = request[:provider] || Scott.Config.provider(config)

    mod =
      case Keyword.get(opts, :provider_module) do
        nil -> resolve_provider(provider, config)
        mod -> mod
      end

    case mod do
      {:error, _} = err -> err
      mod -> mod.complete(request, opts |> Keyword.put(:config, config) |> Keyword.put(:provider_name, provider))
    end
  end

  defp resolve_provider(provider, config) do
    plugin = if Process.whereis(Scott.Plugin.Registry), do: Scott.Plugin.Registry.lookup(:llm_provider, normalize_provider(provider)), else: :error
    case plugin do
      {:ok, mod} -> mod
      _ ->
        type = provider_type(config, provider)
        known = provider in ["anthropic", "openai", "openai_compat"] or is_map(provider_config_raw(config, provider))
        case {provider, type, known} do
          {"anthropic", _, _} -> Scott.LLM.Anthropic
          {"openai", _, _} -> Scott.LLM.OpenAICompat
          {"openai_compat", _, _} -> Scott.LLM.OpenAICompat
          {_, "anthropic", _} -> Scott.LLM.Anthropic
          {_, _, true} -> Scott.LLM.OpenAICompat
          {other, _, false} -> {:error, {:unknown_provider, other}}
        end
    end
  rescue
    _ ->
      type = provider_type(config, provider)
      known = provider in ["anthropic", "openai", "openai_compat"] or is_map(provider_config_raw(config, provider))
      case {provider, type, known} do
        {"anthropic", _, _} -> Scott.LLM.Anthropic
        {_, "anthropic", _} -> Scott.LLM.Anthropic
        {_, _, true} -> Scott.LLM.OpenAICompat
        {other, _, false} -> {:error, {:unknown_provider, other}}
      end
  end

  defp provider_config_raw(config, provider) do
    providers = Scott.Config.get(config, ["providers"]) || %{}
    case Map.get(providers, provider) do
      m when is_map(m) -> m
      _ -> nil
    end
  end

  defp provider_type(config, provider) do
    providers = Scott.Config.get(config, ["providers"]) || %{}
    p = Map.get(providers, provider) || %{}
    Map.get(p, "type") || Map.get(p, :type)
  end

  defp normalize_provider("openai"), do: "openai_compat"
  defp normalize_provider("openai_compat"), do: "openai_compat"
  defp normalize_provider(name), do: name
end
