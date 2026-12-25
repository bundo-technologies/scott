defmodule Scott.Tools.Grep do
  @behaviour Scott.Tools.Behaviour

  @impl true
  def spec do
    %{
      name: "grep",
      description: "Search file contents by regex pattern. Returns matching lines as path:line:content.",
      input_schema: %{
        "type" => "object",
        "properties" => %{
          "pattern" => %{"type" => "string", "description" => "Regex pattern"},
          "path" => %{"type" => "string", "description" => "File or directory to search (default: cwd)"},
          "include" => %{"type" => "string", "description" => "Glob filter, e.g. *.ex"}
        },
        "required" => ["pattern"]
      }
    }
  end

  @impl true
  def execute(args, ctx) do
    with {:ok, regex} <- Regex.compile(args["pattern"] || "") do
      base = Path.expand(args["path"] || ".", ctx.cwd)
      files = files(base, args["include"])

      results =
        files
        |> Enum.flat_map(fn file ->
          case File.read(file) do
            {:ok, content} ->
              content
              |> String.split("\n")
              |> Enum.with_index(1)
              |> Enum.filter(fn {line, _} -> Regex.match?(regex, line) end)
              |> Enum.take(200)
              |> Enum.map(fn {line, n} -> "#{Path.relative_to(file, ctx.cwd)}:#{n}:#{line}" end)

            _ ->
              []
          end
        end)
        |> Enum.take(200)

      {:ok, Enum.join(results, "\n")}
    else
      {:error, reason} -> {:error, "invalid regex: #{inspect(reason)}"}
    end
  end

  defp files(base, include) do
    cond do
      File.regular?(base) ->
        [base]

      include && include != "" ->
        Path.wildcard(Path.join(base, "**/" <> include), match_dot: false)
        |> Enum.filter(&File.regular?/1)
        |> Enum.take(500)

      true ->
        Path.wildcard(Path.join(base, "**/*"), match_dot: false)
        |> Enum.filter(&File.regular?/1)
        |> Enum.take(500)
    end
  end
end
