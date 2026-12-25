# Scott

Scott is a coding agent written in Elixir/OTP, inspired by OpenCode and Claude Code.

It runs in the terminal, talks to LLMs, and uses local tools to read, search, edit files, and run commands in your project.

> Status: MVP in active development (CLI/REPL/TUI working, still evolving).

[Português (Brasil)](README.pt-BR.md)

## What works today

- **Interfaces**: `run` (one-shot), `repl` (interactive), and `tui` (terminal UI powered by TermUI).
- **Providers**: OpenAI-compatible and Anthropic (streaming), plus named custom providers.
- **Tools**: `read_file`, `list_dir`, `glob`, `grep`, `write_file`, `edit_file`, `bash`, and **MCP** (Model Context Protocol) tools exposed as native LLM tools.
- **Modes**: `plan` (read/analyze only) and `build` (edits/commands with permissions).
- **Permissions**: `allow/ask/deny` per tool; interactive approvals can be saved as `always`.
- **Project context**: loads `AGENTS.md` and `SCOTT.md` (from current directory upward).
- **Sessions**: stores local JSON history (`.scott/sessions/...`) and supports `--resume`.
- **Auth**: `~/.config/scott/auth.json` (chmod 0600) for provider API keys, separate from project config.
- **Token usage**: tracked per session (`:token_usage` events, shown in `/context`).
- **Context compaction**: automatic summarization when history exceeds 20 messages.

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

- `/help` — show commands
- `/exit` or `/quit` — leave REPL
- `/new` — start a new session
- `/sessions` — list saved sessions
- `/resume ID|last` — resume a session
- `/mode plan|build` — switch mode
- `/provider NAME` — switch provider (openai, anthropic, or custom)
- `/model NAME` — set model
- `/mcp list` — list configured MCP servers
- `/mcp tools <name>` — list tools from an MCP server
- `/mcp add <name> <cmd> [args]` — add an MCP server (stdio)
- `/mcp remove <name>` — remove an MCP server
- `/plugins` — list system and user plugins
- `/plugins enable <id>` — enable a plugin
- `/plugins disable <id>` — disable a plugin
- `/compact` — manually compact conversation context
- `/context` — show session context and token usage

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
Code blocks are highlighted visually.

### Auth / Providers

API keys are stored separately in `~/.config/scott/auth.json` (chmod 0600), never in project config.

```bash
./scott auth status          # show which providers have keys
./scott auth set openai sk-...   # save an API key
./scott provider list          # list providers and key status
./scott provider use anthropic   # set default provider
```

Environment variables still work and take precedence over config files:

```bash
export SCOTT_PROVIDER=openai
export SCOTT_OPENAI_BASE_URL="https://api.openai.com/v1"
export SCOTT_OPENAI_API_KEY="..."
export SCOTT_OPENAI_MODEL="gpt-4.1-mini"
```

### Custom (named) providers

Add named providers in `~/.config/scott/config.json`:

```json
{
  "default_provider": "mygw",
  "providers": {
    "mygw": {
      "type": "openai_compat",
      "base_url": "https://meu-gateway/v1",
      "model": "meu-modelo"
    },
    "anthropic": {
      "type": "anthropic",
      "base_url": "https://api.anthropic.com",
      "model": "claude-sonnet-4-20250514"
    }
  }
}
```

Then use `./scott provider use mygw` or `--provider mygw`.  
Save the key with `./scott auth set mygw <key>`.

### MCP (Model Context Protocol)

Connect Scott to external MCP servers (stdio). Each MCP tool becomes a native LLM tool callable by name `mcp__<server>__<tool>`.

```bash
./scott mcp add myserver python3 /path/to/mcp_server.py
./scott mcp list
./scott mcp tools myserver
./scott mcp remove myserver
```

MCP server config is persisted in `~/.config/scott/mcp.json` (chmod 0600).

## Configuration

Scott merges config in this order (highest priority last): defaults -> global -> project -> auth -> env -> flags.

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
- Project: `.scott/config.json` (in the project root; overrides global)
- Auth (keys only): `~/.config/scott/auth.json` (chmod 0600)
- MCP servers: `~/.config/scott/mcp.json` (chmod 0600)

Example global config:

```json
{
  "default_provider": "openai",
  "mode": "build",
  "providers": {
    "openai": {
      "base_url": "https://api.openai.com/v1",
      "model": "gpt-4.1-mini"
    }
  },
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

- **System plugins** (built-in Scott modules): providers, tools, store, context, UI (`ui.cli`, `ui.repl`, `ui.tui`), MCP.
  - Internal state: `~/.config/scott/internal/plugins.json`
- **User plugins** (declared by user): global + project config.
  - Global: `~/.config/scott/config.json` (`userPlugins`)
  - Project: `.scott/config.json` (`userPlugins`, overrides global)

User plugin code loading is intentionally restricted: only `trusted: true` + an existing module implementing `manifest/0` is loaded. No arbitrary file execution by default.

## Project structure

```text
lib/scott/
  agent/      # agent loop, prompt, token usage tracking
  llm/        # provider implementations (router, openai_compat, anthropic)
  mcp/        # MCP client and stdio server
  tools/      # tool implementations + registry
  plugin/     # plugin registry/manager/manifest/loader
  plugins/    # built-in system plugin wrappers
  session/    # session state and JSON persistence
  tui/        # TermUI interface
  cli.ex      # CLI/REPL/TUI entrypoint
  config.ex   # config loading (global/project/auth/env)
```

## Development

```bash
mix test
mix compile
```

## Current limitations

- TUI is still evolving (layout/render and diff UX can improve).
- MCP persistent connections work via stdio Port; stateful MCP sessions are best-effort.
- Streaming/events are implemented, but richer UX (panels, full MarkdownViewer/DiffViewer integration) is still pending.
