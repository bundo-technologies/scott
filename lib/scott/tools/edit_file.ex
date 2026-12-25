defmodule Scott.Tools.EditFile do
  @behaviour Scott.Tools.Behaviour

  @impl true
  def spec do
    %{
      name: "edit_file",
      description: "Replace exact text in a file. old_string must match exactly once unless replace_all is true.",
      input_schema: %{
        "type" => "object",
        "properties" => %{
          "path" => %{"type" => "string"},
          "old_string" => %{"type" => "string"},
          "new_string" => %{"type" => "string"},
          "replace_all" => %{"type" => "boolean"}
        },
        "required" => ["path", "old_string", "new_string"]
      }
    }
  end

  @impl true
  def execute(args, ctx) do
    path = Path.expand(args["path"], ctx.cwd)
    old = args["old_string"] || ""
    new = args["new_string"] || ""
    replace_all = args["replace_all"] == true

    cond do
      old == new ->
        {:error, "old_string and new_string must be different"}

      true ->
        with {:ok, content} <- File.read(path) do
          count = count_matches(content, old)

          cond do
            count == 0 -> {:error, "old_string not found in #{path}"}
            count > 1 and not replace_all -> {:error, "old_string matches #{count} times in #{path}; provide more context or set replace_all"}
            true ->
              updated = if replace_all, do: String.replace(content, old, new), else: replace_first(content, old, new)
              case File.write(path, updated) do
                :ok -> {:ok, "edited #{path}"}
                {:error, reason} -> {:error, "edit_file failed for #{path}: #{inspect(reason)}"}
              end
          end
        else
          {:error, reason} -> {:error, "edit_file failed for #{path}: #{inspect(reason)}"}
        end
    end
  end

  defp count_matches(content, needle) do
    content |> String.split(needle) |> length() |> Kernel.-(1)
  end

  defp replace_first(content, old, new) do
    case String.split(content, old, parts: 2) do
      [left, right] -> left <> new <> right
      _ -> content
    end
  end
end
