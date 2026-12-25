defmodule Scott.Agent.Prompt do
  @moduledoc false

  def system(config, cwd) do
    mode = Scott.Config.mode(config)
    ctx = context_module().load(cwd)

    base = """
    You are Scott, a coding agent running in the terminal.
    You help the user with software engineering tasks in the current workspace.

    Working directory: #{cwd}
    Mode: #{mode}

    Rules:
    - Be direct and practical.
    - Use tools to inspect and modify files instead of guessing.
    - Prefer small, correct changes.
    - In plan mode, do not attempt writes or shell side effects; analyze and propose.
    - When using edit_file, copy the old_string exactly.
    - After tool results, continue until the user request is resolved or blocked.
    """

    instructions =
      if ctx.instructions == "" do
        ""
      else
        "\nProject instructions:\n\n#{ctx.instructions}\n"
      end

    base <> instructions
  end

  defp context_module do
    case safe_lookup(:context, "agents_md") do
      {:ok, mod} -> mod
      _ -> Scott.Project.Context
    end
  end

  defp safe_lookup(capability, name) do
    if Process.whereis(Scott.Plugin.Registry) do
      Scott.Plugin.Registry.lookup(capability, name)
    else
      :error
    end
  rescue
    _ -> :error
  end
end
