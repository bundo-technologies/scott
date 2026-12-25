# AGENTS.md

Guide for coding agents working in the **Scott** repository.

## Project goal

Scott is an Elixir/OTP coding agent (CLI + REPL + TUI), inspired by OpenCode and Claude Code. Priority: correct, simple, observable behavior.

## How to run

```bash
mix deps.get
mix compile
mix test
```

Local usage:

```bash
./scott repl --mode plan
./scott run "message" --mode plan
./scott tui --mode plan
```

> `./scott` in this repo is a dev wrapper (`mix run`) to avoid escript TTY issues in the TUI.

## Architecture (quick map)

- `lib/scott/cli.ex` — CLI/REPL/TUI entrypoint, arg parsing, terminal approvals.
- `lib/scott/agent/loop.ex` — main loop (messages -> LLM -> tool calls -> result).
- `lib/scott/agent/prompt.ex` — system prompt + project context.
- `lib/scott/llm/*` — providers (`openai_compat.ex`, `anthropic.ex`) and normalization.
- `lib/scott/tools/*` — tools (`read/list/glob/grep/write/edit/bash`) + registry + diff.
- `lib/scott/session/*` — session state and JSON persistence.
- `lib/scott/tui/app.ex` — TUI (TermUI/Elm) consuming agent events.
- `lib/scott/config.ex` — config merge (defaults/global/project/env/flags).
- `lib/scott/permissions.ex` — permission policy (`allow/ask/deny`) and `plan` mode.
- `lib/scott/plugin/*` — plugin system (registry/manager/manifest/loader).
- `lib/scott/plugins/*` — built-in system plugins (llm, tools, store, context, ui).

## Plugins

- **System plugins**: internal Scott modules. State in `~/.config/scott/internal/plugins.json`.
- **User plugins**: declared in `~/.config/scott/config.json` (global) and `.scott/config.json` (project) under `userPlugins`.
- Do not load arbitrary user plugin code by default; current loader is declaration/validation only.

## Conventions

- Keep changes small and focused.
- Prefer clear code over premature abstractions.
- Do not add dependencies without need.
- Do not use `Jason` for JSON; use Elixir's native `JSON` module.
- Preserve `plan/build` mode behavior and approvals for sensitive actions.
- When changing tools/providers, keep the internal message/tool-call format consistent.

## Safety/behavior rules

- `plan` is read-only (no writes/side-effect execution).
- `bash`, `write_file`, `edit_file` must go through permissions (unless config allows).
- For `edit_file` use exact string replacement (no fuzzy patch).

## Streaming/events

- The loop emits events (`run_started`, `status`, `assistant_delta`, `assistant_done`, `tool_start`, `tool_result`, `completed`, `error`).
- Providers should support `on_delta` when possible.
- CLI and TUI should consume the same event model.

## Tests

- Run `mix test` after relevant changes.
- If there is no coverage for a change, prefer adding a small focused test.
- For provider/loop changes, use mocks/fixtures (no network/keys).

## Practical notes

- Do not commit `_build/`, `deps/`, `.scott/`, or secrets.
- If you change CLI/TUI behavior, validate with a real command (`./scott run ...` or `./scott repl`).
