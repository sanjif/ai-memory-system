# Decisions

Running log: date, decision, reason. Newest last. Deviations from SPEC.md are marked **(deviation)**.

## 2026-11-29 — Phase 1 build

### Tooling and versions (checked 2026-11-29)

| Package / tool                 | Version                                               |
| ------------------------------ | ----------------------------------------------------- |
| Supabase CLI                   | 3.4.0 (`supabase/config.jsonc`)                       |
| Postgres (local image)         | 17.12.0.002                                           |
| `@supabase/supabase-js`        | 2.119.2                                               |
| `@supabase/server`             | 1.9.2 (`withOAuthProtectedResource`, `withSupabase`)  |
| `@supabase/middleware`         | 1.0.0 (`pipeline`)                                    |
| `@modelcontextprotocol/server` | 2.4.0 (`McpServer`, `createMcpHandler`)               |
| `zod`                          | 4.6.7                                                 |
| Deno                           | 2.9.6 (devDependency, for `deno check` / `deno test`) |

- **Docs checked (ground rule 6).** supabase.com, deno.land and the Supabase MCP Server block registry were not reachable from the build environment, so the MCP function follows the documentation shipped inside `@supabase/server@1.9.2` (`docs/mcp.md`, `docs/auth-modes.md`, `docs/api-reference.md`) and the type definitions of `@modelcontextprotocol/server@2.4.0`. Re-check the four pages linked in SPEC §6 before the first deploy.
- **(deviation) MCP function not scaffolded from the block.** `npx shadcn@latest add https://supabase.com/library/r/mcp.json` could not be fetched. The function is written by hand in the shape of `@supabase/server`'s MCP guide: `pipeline([withOAuthProtectedResource(), withSupabase<Database>({ auth: 'user' })], …)` with `createMcpHandler`. If the block is installed later, compare its wiring with `server.ts` and keep the block's where they differ.
- **(deviation) One tool table instead of one file per tool.** `supabase/functions/mcp/tools.ts` holds all 42 tools as a typed table (description, read-only flag, RPC mapping). Input schemas stay in `packages/db/src/schemas.ts` (`ToolInputs`). It keeps the RPC mapping reviewable in one place; split it if it grows.
- **(deviation) MCP tests use `deno test`, not Vitest.** The function is Deno code with `npm:` specifiers; Vitest cannot load it without a second build. `pnpm test:mcp` runs `supabase/functions/mcp/tests/`.
- **Supabase agent skills** (`npx skills add supabase/agent-skills`) were not installed; the build environment could not reach their source. Postgres best practices were applied by hand (definer functions with `search_path = ''` or pinned, explicit revokes, indexes on every filter column).

### Database

- **Migration layout (deviation).** SPEC names `0008_functions.sql`, `0009_cron.sql`, `0010_embeddings.sql`. Here: `0001`–`0006` extensions and tables, `0007` HNSW indexes, `0008` embedding queue and triggers, `0009`–`0017` one file per function group (session, capture, tasks, people/projects, notes/search, agenda, reminders, lifecycle, reads). Cron jobs (`0018_cron.sql`) and `util.process_embeddings` come in Phase 3.
- **Embedding queue in Phase 1.** The `pgmq` queue, content functions and triggers are in the schema now so the queue tests run; nothing consumes the queue until the Phase 3 worker exists.
- **Trigram indexes are GiST, not GIN.** `decode` matches each token with exact lookups first, then a KNN `<->` trigram search (similarity > 0.6). GiST supports the KNN ordering; this took `decode` from ~170 ms to ~22 ms on the test data.
- **Case-insensitive array lookups.** `private.lower_array` (immutable) with GIN indexes on `lower_array(nicknames)` / `lower_array(aliases)` and an index on `lower(full_name)`.
- **Array merges are deterministic.** `private.merge_arrays` keeps first-seen order and drops case-insensitive duplicates, for nicknames, aliases and merged people.
- **Contract errors.** Functions raise `P0001` with a stable code as the message and JSON detail; `packages/db/src/errors.ts` maps them to `DbContractError` with a one-line user message.
- **Clobber guard.** 5-minute window from `app_settings.clobber_window_minutes`; a different actor editing inside it gets `RECENT_EDIT_CONFLICT` with `{ updated_by, updated_at }` unless `p_force`.
- **Local dates.** Due dates and "today" use `preferences.timezone` (default `America/New_York`). Recurrence supports the SPEC subset (`FREQ=DAILY|WEEKLY|MONTHLY`, `INTERVAL`, `BYDAY` for weekly) stepped on the local clock, so DST does not shift reminder times.
- **Advisor lint 0029** (security definer function executable by `authenticated`) is expected on the write functions: they are the only write path and check the caller with `private.assert_caller`.

### MCP function

- **Assistants must come through OAuth.** A token with no `client_id` claim (a plain sign-in session) is refused with `CLIENT_ID_REQUIRED`. The database would otherwise treat it as `user`; the sign-in app, not the MCP endpoint, is where the user acts as themselves.
- **Every tool call checks the caller first**, reads included, with one `whoami()` call per request (memoised). An unmapped or revoked client gets `UNKNOWN_CLIENT` / `CLIENT_REVOKED` instead of an empty result. The actor from that call is the only source of `p_actor`.
- **`whoami` tool** is backed by the `public.whoami()` function (user id, client id, actor) rather than the block's version.
- **`decode` is not marked read-only**, because it bumps `last_referenced_at` on what it matched.
- **Tool results** are JSON text; errors are `isError: true` with `{ code, user_message, detail }`.
- **Resources.** `memory://hot` (markdown from `export_hot_md`) and `memory://plate` (JSON from `my_plate`).
- **Stateless transport.** `createMcpHandler` builds a server per request; no sampling or elicitation (SPEC §6.2).
- **`functions.embed` config entry** is left out until the `embed` function exists (Phase 3), so the CLI does not reference a missing function.
- **`allow_dynamic_registration` is true in the committed config**, as SPEC §6.1 says, for connecting the assistants. Set it false and push once both are mapped.
- **Local verification.** The OAuth integration test (`tests/oauth.test.ts`) signs up a user, registers clients through dynamic registration, runs the authorization-code flow with PKCE, consents as the user and calls the tools with the real tokens, all against the local stack, with the handler served in-process. `supabase functions serve mcp` could not boot in the build environment (the edge-runtime container could not verify the TLS proxy when fetching npm packages), so the function has not yet run inside the edge runtime. Run `supabase functions serve mcp` locally before the first deploy.

## 2026-11-29 — Hosted project

- **Project.** `ai-memory-system`, ref `cjxlhzvamamukbzhfyrh`, Pro plan, region `us-west-2` (Sanji created it; the spec's default was `us-east-1`, which matters only for latency since dates use `preferences.timezone`).
- **(deviation) Migrations applied through the Supabase MCP connector, not `supabase db push`.** The build environment cannot reach `*.supabase.co`, so each file was applied with `apply_migration` under its file name. The connector records timestamp versions (`20261129…`) rather than `0001`…`0017`; see RUNBOOK before the first `db push` from a machine with the CLI.
- **pgvector GUC on the hosted project.** `create function … set hnsw.iterative_scan = strict_order` fails with 42501 on the hosted project (the migration role is not a superuser and the parameter is an unloaded placeholder). `0011` and `0013` now cast a vector first, which loads pgvector and registers the real, user-settable parameter. Local tests unchanged (635 pass).
- **0016 applied by hand.** The connector's confirmation for `0016_fn_lifecycle` (it contains the log-purge `DELETE`s) timed out twice, so Sanji ran the file in the dashboard SQL editor. It was then recorded in `supabase_migrations.schema_migrations` as version `20261129210300`, between 0015 and 0017. The three functions exist, are security definer with `search_path = public, extensions`, and no API role can execute them.

### Hosted checks (2026-11-29, after all 17 migrations)

- Extensions: vector 0.8.2, pgmq 1.5.1, pg_cron 1.6.4, pg_net 0.20.4.
- 13 public tables, all with RLS. `anon` has no table privileges; `authenticated` has no INSERT, UPDATE or DELETE on any table (checked with `has_table_privilege`).
- Function privileges match `tests/02_function_privileges.sql` exactly: `authenticated` executes the 48 public functions and 4 private helpers on the allow-list; `anon` and `service_role` execute nothing in `public` or `private`.
- Security advisor: no ERROR. WARN: lint 0029 on 26 security-definer write functions (expected, see above). INFO: lint 0008 (RLS enabled, no policy) on `app_settings` and `job_runs`, intended, since only definer functions read them.
- Performance advisor: no ERROR or WARN. INFO: 40 unused indexes (the database is empty) and the Auth connection pool is absolute (10), not a percentage; revisit only if the instance size changes.
- **JWT signing key.** Sanji confirmed the hosted project's current key is ECC (P-256), i.e. ES256, which the Supabase OAuth server and `@supabase/server` token verification need (2026-11-29).
