defmodule Scott.Tools.ReadFile do
  @behaviour Scott.Tools.Behaviour

  @impl true
  def spec do
    %{
      name: "read_file",
      description: "Read a UTF-8 text file. Optionally provide offset (1-based line) and limit.",
      input_schema: %{
        "type" => "object",
        "properties" => %{
          "path" => %{"type" => "string", "description" => "File path (relative to cwd or absolute)"},
          "offset" => %{"type" => "integer", "description" => "1-based starting line"},
          "limit" => %{"type" => "integer", "description" => "Max lines to read"}
        },
        "required" => ["path"]
      }
    }
  end

  @impl true
  def execute(args, ctx) do
    path = resolve(args["path"], ctx)
    offset = max((args["offset"] || 1) - 1, 0)
    limit = args["limit"] || 2000

    case File.read(path) do
      {:ok, content} ->
        lines =
          content
          |> String.split("\n")
          |> Enum.drop(offset)
          |> Enum.take(limit)
          |> Enum.with_index(offset + 1)
          |> Enum.map(fn {line, n} -> "#{n}: #{line}" end)
          |> Enum.join("\n")

        {:ok, lines}

      {:error, reason} ->
        {:error, "read_file failed for #{path}: #{inspect(reason)}"}
    end
  end

  defp resolve(path, ctx), do: Path.expand(path, ctx.cwd)
end
