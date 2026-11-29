# Runbook

## Local stack

```sh
supabase start                     # add -x realtime,storage-api,imgproxy,studio,logflare,vector,supavisor,postgres-meta for a lighter stack
supabase db reset                  # re-apply migrations from scratch
pnpm test:db && pnpm test:mcp
supabase functions serve mcp       # serves http://127.0.0.1:54321/functions/v1/mcp
```

MCP Inspector: `npx -y @modelcontextprotocol/inspector`, Streamable HTTP, the URL above. The OAuth sign-in needs the consent page from the sign-in app (Phase 2).

## Hosted project

Every command here changes the hosted project: get Sanji's approval first, then run with `--yes`. Never set `SUPABASE_YES`.

- Project: `ai-memory-system`, ref `cjxlhzvamamukbzhfyrh`, region `us-west-2`, org "Sanji's Personal Projects" (Pro).
- API URL: `https://cjxlhzvamamukbzhfyrh.supabase.co`. MCP endpoint (once deployed): `https://cjxlhzvamamukbzhfyrh.supabase.co/functions/v1/mcp`.
- Migration history: the first 17 were applied with the Supabase MCP connector, so the remote history has timestamp versions with the file names as names. Before the first `supabase db push` from the CLI, run `supabase migration list --remote`; if the CLI shows `0001`…`0017` as not applied, mark them applied with `supabase migration repair --status applied 0001 … 0017` (after approval) rather than pushing them again.
- Signing keys must be asymmetric (ES256 or RS256); `withSupabase` rejects HS256 tokens.
- Migrations: `supabase db push --remote --yes`, then `supabase migration list --remote`.
- Config (OAuth server, `verify_jwt = false` for `mcp`): `supabase config push --yes`.
- Function: `supabase functions deploy mcp --yes`. The consent page must already be live at the Auth Site URL.

## Connecting or reconnecting an assistant

1. Make sure `auth.oauth_server.allow_dynamic_registration` is `true` and pushed.
2. Add the connector in Claude or ChatGPT with the MCP endpoint URL; approve it on the consent page, which maps the client to `claude` or `chatgpt` (`map_oauth_client`).
3. Check with the `whoami` tool.
4. Once both are mapped, set `allow_dynamic_registration` to `false` and push the config again.

## Revoking an assistant

1. Sign-in app → Assistants → revoke (sets `oauth_clients.revoked_at`; enforced at once for function calls and table reads).
2. Delete the client under Authentication → OAuth Apps so its refresh token stops working.

## Changing a shared module

Edit `packages/db/src`, then `pnpm sync:functions` (the gate runs `pnpm check:functions`). After a migration: `pnpm gen:types`, then `pnpm sync:functions`.
