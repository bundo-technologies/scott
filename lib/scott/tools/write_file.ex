defmodule Scott.Tools.WriteFile do
  @behaviour Scott.Tools.Behaviour

  @impl true
  def spec do
    %{
      name: "write_file",
      description: "Create or overwrite a file with content. Creates parent directories.",
      input_schema: %{
        "type" => "object",
        "properties" => %{
          "path" => %{"type" => "string", "description" => "File path"},
          "content" => %{"type" => "string", "description" => "Full file content"}
        },
        "required" => ["path", "content"]
      }
    }
  end

  @impl true
  def execute(args, ctx) do
    path = Path.expand(args["path"], ctx.cwd)
    content = args["content"] || ""
    File.mkdir_p!(Path.dirname(path))

    case File.write(path, content) do
      :ok -> {:ok, "wrote #{path}"}
      {:error, reason} -> {:error, "write_file failed for #{path}: #{inspect(reason)}"}
    end
  end
end
