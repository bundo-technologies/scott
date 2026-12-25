# AGENTS.md

Guia para agentes/coding agents trabalhando no repositório **Scott**.

## Objetivo do projeto

Scott é um agente de código em Elixir/OTP (CLI + REPL + TUI) inspirado no OpenCode e no Claude Code. Prioridade: comportamento correto, simples e observável.

## Como rodar

```bash
mix deps.get
mix compile
mix test
```

Execução local:

```bash
./scott repl --mode plan
./scott run "mensagem" --mode plan
./scott tui --mode plan
```

> O `./scott` neste repo é um wrapper de desenvolvimento (`mix run`) para evitar problemas de TTY do escript na TUI.

## Arquitetura (mapa rápido)

- `lib/scott/cli.ex` — entrada CLI/REPL/TUI, parsing de args, aprovação no terminal.
- `lib/scott/agent/loop.ex` — loop principal (mensagens -> LLM -> tool calls -> resultado).
- `lib/scott/agent/prompt.ex` — prompt de sistema + contexto do projeto.
- `lib/scott/llm/*` — providers (`openai_compat.ex`, `anthropic.ex`) e normalização.
- `lib/scott/tools/*` — tools (`read/list/glob/grep/write/edit/bash`) + registry + diff.
- `lib/scott/session/*` — estado/persistência JSON de sessão.
- `lib/scott/tui/app.ex` — TUI (TermUI/Elm) consumindo eventos do agente.
- `lib/scott/config.ex` — merge de config (defaults/global/projeto/env/flags).
- `lib/scott/permissions.ex` — política de permissão (allow/ask/deny) e modo `plan`.

## Convenções

- Mantenha mudanças pequenas e focadas.
- Prefira código claro a abstrações prematuras.
- Não adicione dependências sem necessidade.
- Não use `Jason` para JSON; use o módulo nativo `JSON` do Elixir.
- Preserve compatibilidade de modos `plan/build` e aprovação para ações sensíveis.
- Ao mexer em tools/providers, mantenha o formato interno de mensagens/tool calls consistente.

## Regras de segurança/comportamento

- `plan` é read-only (sem escrita/execução de side effects).
- `bash`, `write_file`, `edit_file` devem passar por permissão (a menos que config permita).
- Para `edit_file` use substituição exata de string (sem fuzzy patch).

## Streaming/eventos

- O loop emite eventos (`run_started`, `status`, `assistant_delta`, `assistant_done`, `tool_start`, `tool_result`, `completed`, `error`).
- Providers devem suportar `on_delta` quando possível.
- CLI e TUI devem consumir o mesmo modelo de eventos.

## Testes

- Rode `mix test` após mudanças relevantes.
- Se não houver cobertura para o que mudou, prefira adicionar teste pequeno e focado.
- Para mudanças em providers/loop, use mocks/fixtures (não depender de rede/chaves).

## Notas práticas

- Não commitar `_build/`, `deps/`, `.scott/` ou segredos.
- Se alterar comportamento de CLI/TUI, valide com um comando real (`./scott run ...` ou `./scott repl`).
