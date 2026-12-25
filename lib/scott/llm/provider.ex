defmodule Scott.LLM.Provider do
  @moduledoc false

  @callback name() :: String.t()
  @callback complete(map(), keyword()) :: {:ok, map()} | {:error, term()}
end
