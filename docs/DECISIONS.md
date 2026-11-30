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

## 2026-11-29 — Phase 2: the sign-in app (`apps/auth`)

### Versions and docs checked (ground rule 6, 2026-11-29)

| Package / tool            | Version                                                                       |
| ------------------------- | ----------------------------------------------------------------------------- |
| `create-next-app`, `next` | 16.4.6 (React 19.3.0, Tailwind 4.3.3)                                         |
| `@supabase/ssr`           | 0.12.7                                                                        |
| `@supabase/supabase-js`   | 2.119.2 (`auth.oauth.getAuthorizationDetails / approve / deny / revokeGrant`) |
| `@playwright/test`        | 1.63.0 (matches the preinstalled Chromium)                                    |

- **Supabase OAuth 2.1 server**: read "Getting Started with OAuth 2.1 Server" and "MCP Authentication" through the Supabase docs search (supabase.com itself is not reachable from the build environment). The consent page follows its Next.js example: `getAuthorizationDetails`, then `approveAuthorization` / `denyAuthorization`, redirecting to the returned `redirect_url`. The authorization path is joined to the Auth Site URL, so the Site URL must be the sign-in app's origin.
- **Edge Functions and HTML**: Supabase's Edge Functions limits page says HTML is served only on custom domains; otherwise `GET` responses with `text/html` are rewritten to `text/plain`. This is why the consent page lives in a web app (SPEC §9.1).
- **Next.js 16** (from the docs shipped in `next@16.4.6`): `proxy.ts` replaces middleware; `params` and `searchParams` are promises; `PageProps` / `LayoutProps` are generated by `next typegen`, which `pnpm typecheck` runs first.
- **Connector redirect URIs** for the consent page allow-list (`apps/auth/lib/assistant-hosts.ts`):
  - Claude (claude.com/docs/connectors/building/authentication): hosted Claude (web, desktop, mobile, Cowork) uses exactly `https://claude.ai/api/mcp/auth_callback`. Claude Code uses a loopback redirect on a per-session port. Claude registers by DCR unless the server advertises CIMD (Supabase does not), and uses PKCE S256.
  - ChatGPT (developers.openai.com/plugins/build/auth, read through a summary because the page is mostly script): `https://chatgpt.com/connector_platform_oauth_redirect`, or `https://chatgpt.com/connector/oauth/{callback_id}` when the server lacks RFC 9207 issuer identification. Both are allow-listed. It sends a `resource` parameter. Re-check the exact URI when connecting: if ChatGPT registers a different redirect, the consent page shows the unrecognised-host warning and the client stays unmapped, which is the safe failure.

### Decisions

- **(deviation) Not scaffolded from the shadcn / Supabase OAuth Consent blocks.** The shadcn and Supabase block registries are not reachable from the build environment. The app was created with `create-next-app@16.4.6` and the consent page written from Supabase's documented example; the few UI primitives are in `components/ui.tsx` with Tailwind. Swap in shadcn components later if wanted; nothing depends on them.
- **Cache Components off.** `create-next-app@16.4.6` turns on `cacheComponents` and `partialPrefetching`. Every page here reads the session, so nothing could be prerendered; they are off to keep the pages plainly dynamic.
- **The consent decision is re-derived on the server.** The form carries only the authorization id, approve or deny, and (for loopback) the owner's choice. The server action re-reads the authorization, classifies its redirect URI, and maps only on approve. An allow-listed host's actor ignores any form value; an unknown host is never mapped.
- **Allow-list matches origin and path, not host alone.** Stricter than SPEC's "redirect host": `https://claude.ai/api/mcp/auth_callback` exactly; ChatGPT's stable path exactly or its `/connector/oauth/` prefix. `http://` loopback hosts (`localhost`, `127.0.0.1`, `[::1]`) ask which assistant; `https://localhost` is unknown.
- **Unknown hosts can still be approved, unmapped.** SPEC §9.1 offers no assistant choice for them; the token then fails every function with `UNKNOWN_CLIENT` and reads no rows. Such grants are listed under "Other approved clients" on `/settings/assistants` with a button to end them.
- **Revoke also ends the Supabase grant.** `/settings/assistants` calls `revoke_oauth_client` and then `supabase.auth.oauth.revokeGrant({ clientId })`, which (per its type docs) deletes the client's sessions and invalidates its refresh tokens. The Playwright test confirms the refresh token stops working. Deleting the client under Authentication → OAuth Apps is now needed only if `revokeGrant` fails, and the page says so.
- **Sign-in email carries a code and a link.** `supabase/templates/magic-link.html` (used for the magic-link and first-sign-in confirmation emails) shows `{{ .Token }}` and `{{ .ConfirmationURL }}`. The login page takes the code; `/auth/callback` handles the link (`code` via PKCE, or `token_hash`). The hosted project needs the same template pasted in the dashboard (RUNBOOK).
- **`next` after sign-in** must be a same-origin relative path (`lib/safe-next.ts`); anything else goes to `/`.
- **Redirects use the forwarded host.** `/auth/callback` builds its redirect from `x-forwarded-host` / `host` rather than `nextUrl.origin`, which `next start` reports as `localhost` and would drop the cookie set on `127.0.0.1`.
- **Lint.** The root ESLint config ignores `apps/auth`; `pnpm lint` runs the app's own Next.js config, then Prettier over everything.
- **Stock parser.** `scripts/stock-parser.ts` ports `parseTaskMarkdown` and `toMarkdown` from the stock productivity plugin's `dashboard.html` with the regexes unchanged. "Round-trips" is checked as: the four stock sections in order, every task line parsed, and parse → write → parse unchanged. (Text equality cannot hold: the stock writer bolds every title, and `export_tasks_md` writes Done items unbolded as SPEC §4.9 requires.)
- **Local config.** `additional_redirect_urls` is now `http://127.0.0.1:3000/**` (the previous `https://127.0.0.1:3000` matched nothing), and the email templates above are wired in `supabase/config.jsonc`.

### Hosted MCP deploy (2026-11-30)

- Deployed `mcp` to cjxlhzvamamukbzhfyrh through the Supabase connector (`deploy_edge_function`), with Sanji's approval. Version 1, `verify_jwt` false (the function checks the caller's token itself). Files: `mcp/{deno.json,index.ts,server.ts,tools.ts}` and `_shared/{rpc,embedding,errors,schemas}.ts`. `database.types.ts` was left out because it is imported for types only; include it if a redeploy shows a missing-module error.
- Checked 03:33Z: `GET /functions/v1/mcp/.well-known/oauth-protected-resource` → 200, resource `https://cjxlhzvamamukbzhfyrh.supabase.co/functions/v1/mcp`, authorization server `…/auth/v1`. `GET /functions/v1/mcp` with no token → 401 (function logs). Boot time 72 ms.

### Sign-in app host: Cloudflare Workers instead of Vercel (2026-11-30)

- Sanji chose Cloudflare. This replaces SPEC §9.1's "Vercel project": the app runs as the Worker `ai-memory-auth` through `@opennextjs/cloudflare` 1.20.19 (peer range `next >=16.4.5`) and `wrangler` 4.169.1. Versions checked on the npm registry on 2026-11-30; config follows the package's own templates (`templates/wrangler.jsonc`, `templates/open-next.config.ts`), since opennext.js.org and developers.cloudflare.com are not reachable from the build sandbox.
- No R2 incremental cache, image binding or self-reference service: every route reads the session cookie and is dynamic, so there is nothing to cache.
- `proxy.ts` runs as Node.js middleware, which OpenNext marks experimental on Cloudflare. It only refreshes the session cookie. The full Playwright suite (9 tests: sign-in by code and link, consent mapping, unknown and loopback hosts, the TASKS.md export, revoke) passes against `wrangler dev` (workerd) and the local Supabase stack.
- `NEXT_PUBLIC_*` values are inlined at build time, so `cf:build` sets them, and `wrangler.jsonc` `vars` carries them at run time. Both are public (CLAUDE.md); no secret is in the Worker.
- Deploys go through Cloudflare Workers Builds (Git import) because `api.cloudflare.com` is blocked from the cloud sandbox, so `wrangler deploy` cannot run here, and Workers Builds needs no API token outside Cloudflare.
