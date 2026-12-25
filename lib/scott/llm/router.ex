defmodule Scott.LLM.Router do
  @moduledoc false

  @max_retries 3
  @base_backoff 500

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
      mod -> complete_with_retry(mod, request, opts, 0)
    end
  end

  defp complete_with_retry(mod, request, opts, attempt) do
    case mod.complete(
           request,
           opts
           |> Keyword.put(:config, config(opts))
           |> Keyword.put(:provider_name, provider(opts))
         ) do
      {:error, err} ->
        if attempt < @max_retries and retryable?(err) do
          Process.sleep(@base_backoff * :math.pow(2, attempt))
          complete_with_retry(mod, request, opts, attempt + 1)
        else
          {:error, err}
        end

      ok ->
        ok
    end
  end

  defp retryable?({:error, {:unknown_provider, _}}), do: false

  defp retryable?({:error, %{message: msg}}) when is_binary(msg) do
    not String.contains?(msg, "missing") and not String.contains?(msg, "invalid")
  end

  defp retryable?(_), do: true

  defp config(opts), do: Keyword.fetch!(opts, :config)
  defp provider(opts), do: Keyword.get(opts, :provider_name) || Keyword.get(opts, :provider)

  defp resolve_provider(provider, config) do
    plugin =
      if Process.whereis(Scott.Plugin.Registry),
        do: Scott.Plugin.Registry.lookup(:llm_provider, normalize_provider(provider)),
        else: :error

    case plugin do
      {:ok, mod} ->
        mod

      _ ->
        type = provider_type(config, provider)

        known =
          provider in ["anthropic", "openai", "openai_compat"] or
            is_map(provider_config_raw(config, provider))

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

      known =
        provider in ["anthropic", "openai", "openai_compat"] or
          is_map(provider_config_raw(config, provider))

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
