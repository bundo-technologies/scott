defmodule Scott do
  @moduledoc """
  Scott coding agent core API.
  """

  def run(prompt, opts \\ []) do
    cwd = Keyword.get(opts, :cwd, File.cwd!())
    config = Keyword.get(opts, :config, Scott.Config.load(cwd))

    Scott.Agent.Loop.run([Scott.LLM.Message.user(prompt)],
      config: config,
      cwd: cwd,
      mode: Keyword.get(opts, :mode, Scott.Config.mode(config)),
      model: Keyword.get(opts, :model, Scott.Config.model(config)),
      provider: Keyword.get(opts, :provider, Scott.Config.provider(config)),
      approver: Keyword.get(opts, :approver),
      on_event: Keyword.get(opts, :on_event, fn _ -> :ok end)
    )
  end
end
