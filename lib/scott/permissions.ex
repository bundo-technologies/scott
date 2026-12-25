defmodule Scott.Permissions do
  @moduledoc false

  @read_tools ~w(read_file list_dir glob grep)

  def allowed?(tool, args, ctx) do
    mode = ctx[:mode] || Scott.Config.mode(ctx.config)

    cond do
      mode == "plan" and tool not in @read_tools ->
        {:deny, "plan mode: #{tool} is not allowed (read-only)"}

      true ->
        case Scott.Config.permission(ctx.config, tool) do
          "allow" -> :allow
          "deny" -> {:deny, "denied by config: #{tool}"}
          "ask" -> ask(tool, args, ctx)
          _ -> ask(tool, args, ctx)
        end
    end
  end

  defp ask(tool, args, ctx) do
    approver = ctx[:approver]

    if is_function(approver, 2) do
      case approver.(tool, args) do
        :allow -> :allow
        {:deny, reason} -> {:deny, reason}
        _ -> {:deny, "permission denied for #{tool}"}
      end
    else
      {:deny, "permission required for #{tool} (no approver)"}
    end
  end
end
