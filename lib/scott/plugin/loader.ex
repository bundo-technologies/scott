defmodule Scott.Plugin.Loader do
  @moduledoc false

  alias Scott.Plugin.Manifest
  alias Scott.Plugin.UserPlugin

  @doc """
  Validates a user plugin declaration.

  Safe by default: this function DOES NOT load or execute plugin code from `path`.
  It only validates/normalizes the declaration so callers can inspect it.

  Returns `{:ok, %Scott.Plugin.UserPlugin{}}` or `{:error, reason}`.
  """
  @spec load(map()) :: {:ok, UserPlugin.t()} | {:error, String.t()}
  def load(decl) when is_map(decl) do
    case Manifest.normalize(decl) do
      {:ok, %UserPlugin{} = plugin} ->
        # TODO(trusted-loading): when trusted plugin loading is implemented,
        # only load code from explicit, trusted local paths after user opt-in.
        # Never load arbitrary code paths by default.
        {:ok, plugin}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def load(_), do: {:error, "plugin declaration must be a map"}

  @spec validate(map()) :: {:ok, UserPlugin.t()} | {:error, String.t()}
  def validate(decl), do: load(decl)

  @doc """
  Validates a manifest (list or keyed map) of user plugin declarations.
  Returns `{:ok, [%Scott.Plugin.UserPlugin{}]}` or `{:error, reason}`.
  """
  @spec load_all(list() | map()) :: {:ok, [UserPlugin.t()]} | {:error, String.t()}
  def load_all(decls) do
    Manifest.normalize_all(decls)
  end
end
