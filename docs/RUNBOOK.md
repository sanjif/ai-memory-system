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

### Sign-in app on Vercel and Auth settings (Phase 2)

Supabase Auth settings are changed in the dashboard (the CLI cannot reach the project from the build environment). Each is a hosted change: approval first.

1. Vercel project `ai-memory-auth`: root directory `apps/auth`, Node 22+, env `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` only.
2. Authentication → URL Configuration: Site URL = the Vercel production URL; add `<that URL>/**` to Redirect URLs.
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
