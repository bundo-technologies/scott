defmodule Scott.Tools.Bash do
  @behaviour Scott.Tools.Behaviour

  @impl true
  def spec do
    %{
      name: "bash",
      description: "Run a shell command in the project working directory. Use for builds, tests, git, and system inspection.",
      input_schema: %{
        "type" => "object",
        "properties" => %{
          "command" => %{"type" => "string", "description" => "Shell command to execute"},
          "timeout_ms" => %{"type" => "integer", "description" => "Timeout in milliseconds (default 120000)"}
        },
        "required" => ["command"]
      }
    }
  end

  @impl true
  def execute(args, ctx) do
    command = args["command"] || ""
    timeout = args["timeout_ms"] || 120_000

    task = Task.async(fn ->
      System.cmd("bash", ["-lc", command], cd: ctx.cwd, stderr_to_stdout: true, env: [])
    end)

    case Task.yield(task, timeout) || Task.shutdown(task, :brutal_kill) do
      {:ok, {output, code}} ->
        output = truncate(output, 30_000)
        {:ok, "exit_code=#{code}\n#{output}"}

      nil ->
        {:error, "command timed out after #{timeout}ms"}

      {:exit, reason} ->
        {:error, "command failed: #{inspect(reason)}"}
    end
  end

  defp truncate(text, max) when byte_size(text) <= max, do: text
  defp truncate(text, max), do: binary_part(text, 0, max) <> "\n...[truncated]"
end
