defmodule Scott.Tools.Glob do
  @behaviour Scott.Tools.Behaviour

  @impl true
  def spec do
    %{
      name: "glob",
      description: "Find files matching a glob pattern.",
      input_schema: %{
        "type" => "object",
        "properties" => %{
          "pattern" => %{"type" => "string", "description" => "Glob pattern, e.g. **/*.ex"},
          "path" => %{"type" => "string", "description" => "Base directory (default: cwd)"}
        },
        "required" => ["pattern"]
      }
    }
  end

  @impl true
  def execute(args, ctx) do
    base = Path.expand(args["path"] || ".", ctx.cwd)
    pattern = Path.join(base, args["pattern"] || "**/*")

    matches =
      pattern
      |> Path.wildcard(match_dot: false)
      |> Enum.take(500)
      |> Enum.map(fn p -> Path.relative_to(p, ctx.cwd) end)

    {:ok, Enum.join(matches, "\n")}
  end
end
