# Scott

[English](README.md)

Scott é um agente de código em Elixir/OTP, inspirado no OpenCode e no Claude Code.

Ele roda no terminal, conversa com modelos de IA, e usa ferramentas locais para ler, buscar, editar arquivos e executar comandos no seu projeto.

> Status: MVP em desenvolvimento (CLI/REPL/TUI funcionais, ainda evoluindo).

## O que já funciona

- **Interfaces**: `run` (one-shot), `repl` (interativo) e `tui` (interface de terminal com TermUI).
- **Providers**: OpenAI-compatible e Anthropic (com streaming), além de provedores customizados nomeados.
- **Ferramentas**: `read_file`, `list_dir`, `glob`, `grep`, `write_file`, `edit_file`, `bash` e **MCP** (Model Context Protocol) expostas como ferramentas nativas do LLM.
- **Modos**: `plan` (somente leitura/análise) e `build` (edição/execução conforme permissão).
- **Permissões**: `allow/ask/deny` por ferramenta; no prompt interativo dá para aprovar sempre (`a`) e salvar no config.
- **Contexto do projeto**: carrega `AGENTS.md` e `SCOTT.md` (do diretório atual para cima).
- **Sessões**: salva histórico em JSON local (`.scott/sessions/...`) e suporta `--resume`.
- **Auth**: chaves de API em `~/.config/scott/auth.json` (chmod 0600), separadas do config do projeto.
- **Uso de tokens**: rastreado por sessão (eventos `:token_usage`, mostrados no `/context`).
- **Compactação de contexto**: resumo automático quando o histórico excede 20 mensagens.

## Requisitos

- Elixir `~> 1.18` (testado com 1.19)
- Erlang/OTP 28+
- `mix`

## Instalação (dev)

```bash
cd projects/scott
mix deps.get
mix compile
```

## Uso

### REPL (recomendado para começar)

```bash
./scott repl --mode plan --provider openai --model gpt-4.1-mini
```

Comandos no REPL:

- `/help` — mostra comandos
- `/exit` ou `/quit` — sai do REPL
- `/new` — inicia uma nova sessão
- `/sessions` — lista sessões salvas
- `/resume ID|last` — retoma uma sessão
- `/mode plan|build` — alterna modo
- `/provider NOME` — alterna provedor (openai, anthropic ou customizado)
- `/model NOME` — define o modelo
- `/mcp list` — lista servidores MCP configurados
- `/mcp tools <nome>` — lista ferramentas de um servidor MCP
- `/mcp add <nome> <cmd> [args]` — adiciona um servidor MCP (stdio)
- `/mcp remove <nome>` — remove um servidor MCP
- `/plugins` — lista plugins do sistema e do usuário
- `/plugins enable <id>` — habilita um plugin
- `/plugins disable <id>` — desabilita um plugin
- `/compact` — compacta manualmente o contexto da conversa
- `/context` — mostra contexto da sessão e uso de tokens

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
Blocos de código são destacados visualmente.

### Auth / Provedores

Chaves de API são armazenadas separadamente em `~/.config/scott/auth.json` (chmod 0600), nunca no config do projeto.

```bash
./scott auth status          # mostra quais provedores têm chave
./scott auth set openai sk-...   # salva uma chave de API
./scott provider list          # lista provedores e status de chave
./scott provider use anthropic   # define provedor padrão
```

Variáveis de ambiente ainda funcionam e têm precedência sobre arquivos de config:

```bash
export SCOTT_PROVIDER=openai
export SCOTT_OPENAI_BASE_URL="https://api.openai.com/v1"
export SCOTT_OPENAI_API_KEY="..."
export SCOTT_OPENAI_MODEL="gpt-4.1-mini"
```

### Provedores customizados nomeados

Adicione provedores nomeados em `~/.config/scott/config.json`:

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

Depois use `./scott provider use mygw` ou `--provider mygw`.  
Salve a chave com `./scott auth set mygw <chave>`.

### MCP (Model Context Protocol)

Conecte Scott a servidores MCP externos (stdio). Cada ferramenta MCP se torna uma ferramenta nativa do LLM, chamável pelo nome `mcp__<servidor>__<ferramenta>`.

```bash
./scott mcp add myserver python3 /caminho/para/mcp_server.py
./scott mcp list
./scott mcp tools myserver
./scott mcp remove myserver
```

A configuração do servidor MCP é persistida em `~/.config/scott/mcp.json` (chmod 0600).

## Configuração

Scott mescla a config nesta ordem (maior prioridade por último): defaults -> global -> projeto -> auth -> env -> flags.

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

### Arquivos de config

- Global: `~/.config/scott/config.json`
- Projeto: `.scott/config.json` (na raiz do projeto; sobrescreve global)
- Auth (apenas chaves): `~/.config/scott/auth.json` (chmod 0600)
- Servidores MCP: `~/.config/scott/mcp.json` (chmod 0600)

Exemplo de config global:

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

## Segurança e permissões

- `plan`: bloqueia escrita/execução (fluxo de leitura/análise).
- `build`: permite ferramentas conforme política.
- Para `edit_file`/`write_file`, o Scott mostra um preview de diff antes da aprovação.
- Para `bash`, mostra o comando antes da aprovação.

## Plugins (core + plugins)

Scott está migrando para uma arquitetura plugin-first:

- **System plugins** (módulos internos do Scott): providers, tools, store, context, UI (`ui.cli`, `ui.repl`, `ui.tui`), MCP.
  - Estado interno: `~/.config/scott/internal/plugins.json`
- **User plugins** (declarados pelo usuário): config global + projeto.
  - Global: `~/.config/scott/config.json` (`userPlugins`)
  - Projeto: `.scott/config.json` (`userPlugins`, sobrescreve global)

O carregamento de código de user plugin é intencionalmente restrito: apenas `trusted: true` + um módulo existente que implementa `manifest/0` é carregado. Nenhuma execução de arquivo arbitrário por padrão.

## Estrutura do projeto

```text
lib/scott/
  agent/      # loop do agente, prompt, rastreamento de tokens
  llm/        # implementações de provider (router, openai_compat, anthropic)
  mcp/        # cliente e servidor stdio MCP
  tools/      # implementações de ferramentas + registry
  plugin/     # registry/manager/manifest/loader de plugins
  plugins/    # wrappers de system plugins built-in
  session/    # sessão e persistência JSON
  tui/        # interface TermUI
  cli.ex      # entrada CLI/REPL/TUI
  config.ex   # carregamento de config (global/projeto/auth/env)
```

## Desenvolvimento

```bash
mix test
mix compile
```

## Limitações atuais

- TUI ainda está em evolução (layout/render e UX de diff podem melhorar).
- Conexões MCP persistentes funcionam via stdio Port; sessões MCP com estado são best-effort.
- Streaming e eventos estão implementados, mas ainda há espaço para UX mais rica (painéis, MarkdownViewer/DiffViewer completo).
