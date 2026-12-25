defmodule Scott.Tools.ListDir do
  @behaviour Scott.Tools.Behaviour

  @impl true
  def spec do
    %{
      name: "list_dir",
      description: "List files and directories at a path.",
      input_schema: %{
        "type" => "object",
        "properties" => %{
          "path" => %{"type" => "string", "description" => "Directory path (relative to cwd or absolute)"}
        },
        "required" => ["path"]
      }
    }
  end

  @impl true
  def execute(args, ctx) do
    path = Path.expand(args["path"] || ".", ctx.cwd)

    case File.ls(path) do
      {:ok, entries} ->
        lines =
          entries
          |> Enum.sort()
          |> Enum.map(fn name ->
            full = Path.join(path, name)
            if File.dir?(full), do: name <> "/", else: name
          end)

        {:ok, Enum.join(lines, "\n")}

      {:error, reason} ->
        {:error, "list_dir failed for #{path}: #{inspect(reason)}"}
    end
  end
end
