# Scott

Scott is a coding agent written in Elixir/OTP, inspired by OpenCode and Claude Code.

It runs in the terminal, talks to LLMs, and uses local tools to read, search, edit files, and run commands in your project.

> Status: MVP in active development (CLI/REPL/TUI working, still evolving).

[Português (Brasil)](README.pt-BR.md)

## What works today

- **Interfaces**: `run` (one-shot), `repl` (interactive), and `tui` (terminal UI powered by TermUI).
- **Providers**: OpenAI-compatible and Anthropic (streaming).
- **Tools**: `read_file`, `list_dir`, `glob`, `grep`, `write_file`, `edit_file`, `bash`.
- **Modes**: `plan` (read/analyze only) and `build` (edits/commands with permissions).
- **Permissions**: `allow/ask/deny` per tool; interactive approvals can be saved as `always`.
- **Project context**: loads `AGENTS.md` and `SCOTT.md` (from current directory upward).
- **Sessions**: stores local JSON history (`.scott/sessions/...`) and supports `--resume`.

## Requirements

- Elixir `~> 1.18` (tested with 1.19)
- Erlang/OTP 28+
- `mix`

## Setup (dev)

```bash
cd projects/scott
mix deps.get
mix compile
```

## Usage

### REPL (recommended starting point)

```bash
./scott repl --mode plan --provider openai --model gpt-4.1-mini
```

REPL commands:

- `/help`
- `/mode plan|build`
- `/provider openai|anthropic`
- `/model NAME`
- `/sessions`
- `/resume ID|last`
- `/new`
- `/exit`

### One-shot

```bash
./scott run "explain this project" --mode plan
```

### TUI

```bash
./scott tui --mode plan
```

Basic keys: `Enter` send, `Esc` quit, `PgUp/PgDn` scroll.  
Permission prompt: `y` allow, `n` deny, `a` allow and save.

## Configuration

Scott merges config in this order (highest priority last): defaults -> global -> project -> env -> flags.

### Environment variables

OpenAI-compatible:

```bash
export SCOTT_PROVIDER=openai
export SCOTT_OPENAI_BASE_URL="https://api.openai.com/v1"
export SCOTT_OPENAI_API_KEY="..."
export SCOTT_OPENAI_MODEL="gpt-4.1-mini"
```

Anthropic:

```bash
export SCOTT_PROVIDER=anthropic
export SCOTT_ANTHROPIC_API_KEY="..."
export SCOTT_ANTHROPIC_MODEL="claude-sonnet-4-20250514"
export SCOTT_ANTHROPIC_VERSION="2023-06-01"
```

Common:

```bash
export SCOTT_MODE=plan   # or build
export SCOTT_MODEL="..."
```

### Config files

- Global: `~/.config/scott/config.json`
- Project: `.scott/config.json` (in the project root)

Example:

```json
{
  "provider": "openai",
  "mode": "build",
  "permissions": {
    "read_file": "allow",
    "list_dir": "allow",
    "glob": "allow",
    "grep": "allow",
    "write_file": "ask",
    "edit_file": "ask",
    "bash": "ask"
  }
}
```

## Safety and permissions

- `plan`: blocks writes/side-effect execution (read/analyze flow).
- `build`: allows tools according to policy.
- For `edit_file`/`write_file`, Scott shows a diff preview before approval.
- For `bash`, Scott shows the command before approval.

## Plugins (core + plugins)

Scott is moving to a plugin-first architecture:

- **System plugins** (built-in Scott modules): providers, tools, store, context, UI (`ui.cli`, `ui.repl`, `ui.tui`).
  - Internal state: `~/.config/scott/internal/plugins.json`
- **User plugins** (declared by user): global + project config.
  - Global: `~/.config/scott/config.json` (`userPlugins`)
  - Project: `.scott/config.json` (`userPlugins`, overrides global)

User plugin code loading is intentionally restricted for now (declaration/validation scaffold only).

## Project structure

```text
lib/scott/
  agent/      # agent loop and prompt
  llm/        # provider implementations
  tools/      # tool implementations
  session/    # session state and JSON persistence
  tui/        # TermUI interface
  plugin/     # plugin registry/manager/manifest/loader
  plugins/    # built-in system plugin wrappers
  cli.ex      # CLI/REPL/TUI entrypoint
```

## Development

```bash
mix test
mix compile
```

## Current limitations

- TUI is still evolving (layout/render and diff UX can improve).
- Streaming/events are implemented, but richer UX (panels, full MarkdownViewer/DiffViewer integration) is still pending.
- Test coverage is still small (next priority).
