defmodule Scott.Tools.Behaviour do
  @moduledoc false
  @callback spec() :: map()
  @callback execute(map(), map()) :: {:ok, String.t()} | {:error, term()}
end
