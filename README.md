# AI Memory System

A Supabase-backed memory and task system that Claude and ChatGPT share. Both assistants connect to one MCP server (a Supabase Edge Function) over OAuth 2.1, and every read and write runs as the signed-in user under row-level security. The product requirements are in [`docs/prd.md`](docs/prd.md); how it is built is in [`SPEC.md`](SPEC.md).

## Status

| Phase                 | What                                                                      | State                                                                                                     |
| --------------------- | ------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------- |
| 1 — Storage           | Schema, Postgres functions, pgTAP tests, `packages/db`                    | Built and green on the local stack; not yet pushed to a hosted project                                    |
| 2 — Access + behavior | MCP function (built early, see below), sign-in app, behavior spec, parity | MCP function and sign-in app built and tested locally; not deployed; behavior spec and parity not started |
| 3 — Automation        | Cron, embeddings worker, secrets                                          | Not started (the embedding queue and triggers are already in the schema)                                  |
| 4 — Surface           | Dashboard artifact, MCP App                                               | Not started                                                                                               |

## Repo map

- `supabase/migrations/` — numbered SQL, one concern per file (extensions, tables, indexes, the embedding queue, then one file per function group).
- `supabase/tests/` — pgTAP tests, one file per area. `_helpers.psql` sets up the test owner, clients and roles.
- `apps/auth/` — the sign-in app (Next.js 16): email sign-in, the OAuth consent page, connected assistants, markdown exports. Playwright tests in `apps/auth/tests`.
- `supabase/templates/` — Auth email templates (the sign-in code email).
- `supabase/functions/mcp/` — the MCP server: `server.ts` (wiring), `tools.ts` (the 42 tools), `tests/`.
- `supabase/functions/_shared/` — generated copies of `packages/db/src`; do not edit.
- `packages/db/` — generated database types, Zod schemas (incl. every tool's input), typed RPC wrappers, contract errors, the embedding provider.
- `scripts/` — `gate.ts` (phase gates), `sync-functions.ts` (refreshes `_shared`), `stock-parser.ts` (the stock TASKS.md parser, for the export round trip).
- `docs/` — decisions, runbook, parking lot.

## Commands

```sh
pnpm install
supabase start                # local stack (Docker)
pnpm test:db                  # pgTAP: supabase test db
pnpm test                     # packages/db unit tests (Vitest)
pnpm test:mcp                 # MCP unit tests + OAuth integration tests against the local stack
pnpm test:auth                # sign-in app Playwright tests against the local stack
pnpm typecheck && pnpm lint
pnpm gen:types                # after a migration; then pnpm sync:functions
pnpm gate 1                   # the Phase 1 gate (SPEC §10)
```
