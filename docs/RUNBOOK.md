# Runbook

## Local stack

```sh
supabase start                     # add -x realtime,storage-api,imgproxy,studio,logflare,vector,supavisor,postgres-meta for a lighter stack
supabase db reset                  # re-apply migrations from scratch
pnpm test:db && pnpm test:mcp
supabase functions serve mcp       # serves http://127.0.0.1:54321/functions/v1/mcp
```

MCP Inspector: `npx -y @modelcontextprotocol/inspector`, Streamable HTTP, the URL above. The OAuth sign-in needs the consent page, so run the sign-in app too.

## Sign-in app (`apps/auth`)

```sh
cp apps/auth/.env.example apps/auth/.env.local   # local URL and the local publishable key (supabase status)
pnpm --filter @ai-memory/auth dev --hostname 127.0.0.1   # http://127.0.0.1:3000, the local Auth site_url
pnpm test:auth                                   # Playwright; builds and starts the app itself
```

Local sign-in emails land in Mailpit at http://127.0.0.1:54324.

## Hosted project

Every command here changes the hosted project: get Sanji's approval first, then run with `--yes`. Never set `SUPABASE_YES`.

- Project: `ai-memory-system`, ref `cjxlhzvamamukbzhfyrh`, region `us-west-2`, org "Sanji's Personal Projects" (Pro).
- API URL: `https://cjxlhzvamamukbzhfyrh.supabase.co`. MCP endpoint (once deployed): `https://cjxlhzvamamukbzhfyrh.supabase.co/functions/v1/mcp`.
- Migration history: the first 17 were applied with the Supabase MCP connector, so the remote history has timestamp versions with the file names as names. Before the first `supabase db push` from the CLI, run `supabase migration list --remote`; if the CLI shows `0001`…`0017` as not applied, mark them applied with `supabase migration repair --status applied 0001 … 0017` (after approval) rather than pushing them again.
- Signing keys must be asymmetric (ES256 or RS256); `withSupabase` rejects HS256 tokens.
- Migrations: `supabase db push --remote --yes`, then `supabase migration list --remote`.
- Config (OAuth server, `verify_jwt = false` for `mcp`): `supabase config push --yes`.
- Function: `supabase functions deploy mcp --yes`. The consent page must already be live at the Auth Site URL.

### Sign-in app on Cloudflare Workers and Auth settings (Phase 2)

Supabase Auth settings are changed in the dashboard (the CLI cannot reach the project from the build environment). Each is a hosted change: approval first.

1. Cloudflare Worker `ai-memory-auth` (OpenNext adapter, `apps/auth/wrangler.jsonc`), deployed by Workers Builds from GitHub: Workers & Pages → Create → Import a repository → `sanjif/ai-memory-system`; project name `ai-memory-auth` (must match `name` in `wrangler.jsonc`); production branch `main` (`claude/project-thread-2e82kp` until PRs #1 and #2 merge); root directory left at the repo root so the pnpm lockfile is found; build command `pnpm install --frozen-lockfile && pnpm --filter @ai-memory/auth cf:build`; deploy command `pnpm --filter @ai-memory/auth exec opennextjs-cloudflare deploy`; build variable `NODE_VERSION=22.23.4`. The build image only has pnpm for its preinstalled Node versions (22.23.4 and 24.22.1 on 2026-11-30); `NODE_VERSION=22` installed 22.23.5 without pnpm and the build failed with "No preset version installed for command pnpm". The two public Supabase values are in `cf:build` and `wrangler.jsonc` `vars`; no secrets. From a machine with Cloudflare access, `pnpm --filter @ai-memory/auth cf:deploy` does the same after `wrangler login`.
   - Preview locally on the Workers runtime: `opennextjs-cloudflare build` with `.env.local` loaded, then `wrangler dev --port 3000 --var NEXT_PUBLIC_SUPABASE_URL:… --var NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY:…`; the Playwright suite reuses a server already on :3000.
2. Authentication → URL Configuration: Site URL = the Worker's production URL (`https://ai-memory-auth.<subdomain>.workers.dev`); add `<that URL>/**` to Redirect URLs.
3. Authentication → OAuth Server: enabled, Authorization Path `/oauth/consent`, dynamic registration on while connecting.
4. Authentication → Emails: paste `supabase/templates/magic-link.html` into the Magic Link and Confirm signup templates (subject "Your AI Memory sign-in code") so the email carries a code.
5. Sign in once on the app as the owner, then Authentication → Sign In / Providers: turn off "Allow new users to sign up".

## Connecting or reconnecting an assistant

1. Make sure `auth.oauth_server.allow_dynamic_registration` is `true` and pushed.
2. Add the connector in Claude or ChatGPT with the MCP endpoint URL; approve it on the consent page, which maps the client to `claude` or `chatgpt` (`map_oauth_client`).
3. Check with the `whoami` tool.
4. Once both are mapped, set `allow_dynamic_registration` to `false` and push the config again.

## Revoking an assistant

1. Sign-in app → Connected assistants → Revoke. This sets `oauth_clients.revoked_at` (enforced at once for function calls and table reads) and revokes the Supabase grant, which ends the client's sessions and refresh tokens.
2. Only if the page says the grant could not be ended: delete the client under Authentication → OAuth Apps.

## Changing a shared module

Edit `packages/db/src`, then `pnpm sync:functions` (the gate runs `pnpm check:functions`). After a migration: `pnpm gen:types`, then `pnpm sync:functions`.

## Hosted MCP endpoint

- URL: `https://cjxlhzvamamukbzhfyrh.supabase.co/functions/v1/mcp` (deployed 2026-11-30, version 1).
- Redeploy: `supabase functions deploy mcp --project-ref cjxlhzvamamukbzhfyrh --no-verify-jwt` after Sanji approves, or the Supabase connector's `deploy_edge_function` from a cloud session.
