# Scott

[English](README.md)

Scott é um agente de código em Elixir/OTP, inspirado no OpenCode e no Claude Code.

Ele roda no terminal, conversa com modelos de IA, e usa ferramentas locais para ler, buscar, editar arquivos e executar comandos no seu projeto.

> Status: MVP em desenvolvimento (CLI/REPL/TUI funcionais, ainda evoluindo).

## O que já funciona

- **Interfaces**: `run` (one-shot), `repl` (interativo) e `tui` (interface de terminal com TermUI).
- **Providers**: OpenAI-compatible e Anthropic (com streaming).
- **Ferramentas**: `read_file`, `list_dir`, `glob`, `grep`, `write_file`, `edit_file`, `bash`.
- **Modos**: `plan` (somente leitura/análise) e `build` (com edição/execução conforme permissão).
- **Permissões**: `allow/ask/deny` por ferramenta; no prompt interativo dá para aprovar sempre (`a`) e salvar no config.
- **Contexto do projeto**: carrega `AGENTS.md` e `SCOTT.md` (do diretório atual para cima).
- **Sessões**: salva histórico em JSON local (`.scott/sessions/...`) e suporta `--resume`.

## Requisitos

- Elixir `~> 1.18` (testado com 1.19)
- Erlang/OTP 28+
- `mix` e dependências do projeto

## Instalação (dev)

```bash
cd projects/scott
mix deps.get
mix compile
```

## Uso

### REPL (recomendado para começar)

```bash
./scott repl --mode plan --provider openai --model iceman-contributor-free
```

Comandos no REPL:

- `/help`
- `/mode plan|build`
- `/provider openai|anthropic`
- `/model NOME`
- `/sessions`
- `/resume ID|last`
- `/new`
- `/exit`

### One-shot

```bash
./scott run "explique este projeto" --mode plan
```

### TUI

```bash
./scott tui --mode plan
```

Atalhos básicos: `Enter` envia, `Esc` sai, `PgUp/PgDn` rola.  
Quando houver pedido de permissão: `y` permite, `n` nega, `a` permite e salva.

## Configuração

Scott lê configuração nesta ordem (maior prioridade por último): defaults -> global -> projeto -> env -> flags.

### Variáveis de ambiente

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

Comuns:

```bash
export SCOTT_MODE=plan   # ou build
export SCOTT_MODEL="..."
```

### Config do projeto

Arquivo: `.scott/config.json` (no projeto).

Exemplo:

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

## Segurança e permissões

- `plan`: bloqueia escrita/execução (fluxo de leitura/análise).
- `build`: permite ferramentas conforme política.
- Para `edit_file`/`write_file`, o Scott mostra um preview de diff antes da aprovação.
- Para `bash`, mostra o comando antes da aprovação.

## Estrutura do projeto

```text
lib/scott/
  agent/      # loop do agente e prompt
  llm/        # providers (openai-compatible, anthropic)
  tools/      # ferramentas e registry
  session/    # sessão e persistência JSON
  tui/        # interface TermUI
  cli.ex      # entrada CLI/REPL/TUI
```

## Desenvolvimento

```bash
mix test
mix compile
```

## Limitações atuais

- TUI ainda está em evolução (layout/render e UX de diff podem melhorar).
- Streaming e eventos estão implementados, mas ainda há espaço para UX mais rica (painéis, MarkdownViewer/DiffViewer completo).
- Sem suíte de testes ampla ainda (prioridade próxima).

## Nome

Scott é um projeto experimental inspirado nas ideias do OpenCode e do Claude Code, com implementação própria em Elixir.
