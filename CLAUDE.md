# CLAUDE.md

`SPEC.md` is the reference for how this system is built; `docs/prd.md` is the reference for what. Read the section you are working on before changing anything.

## Ground rules (SPEC §0.3)

- Never commit secrets. `.env*` is gitignored except `.env.example`. The Supabase secret key, access token and the OpenAI and Anthropic keys live only in `.env.local`, Supabase secrets, Vault and Vercel env vars. The publishable key is not a secret.
- Stop and ask at every ⏸ ASK in SPEC.md. Decide everything else and record it in `docs/DECISIONS.md`.
- Hosted-project changes need Sanji's approval: `db push`, `config push`, `functions deploy`, `secrets set`. List them, get approval, then run with `--yes`. Never set `SUPABASE_YES`. The CLI acts on the local stack by default.
- Writes go through Postgres functions. No `INSERT/UPDATE/DELETE` from the MCP server, the dashboard or the behavior spec.
- Nothing the user stored is hard-deleted: archive, cancel or drop instead. Only system logs are purged.
- Verify, don't assume: check the official docs before §6, §7.3 and §9 work and note the date in `docs/DECISIONS.md`.
- Tests before gates: every §4 function has a pgTAP test, every §6 tool has a test.
- One user. Keep `owner_id` and RLS; build no sign-up, roles or sharing.
- No workarounds for a blocked step (OAuth, parity). Stop and ask.
- The MCP function uses no secret or service-role key; it acts only with the caller's token (the gate greps for this).

## Repo map

See `README.md` → Repo map. Key rules for each area:

- `supabase/migrations/`: add a new numbered file; never edit one that has been pushed to the hosted project. Every new function gets explicit `revoke … from public, anon, authenticated, service_role` and a `grant` only where SPEC §4 says so; `02_function_privileges.sql` holds the allow-list.
- `packages/db/src/`: the source for types, schemas and RPC wrappers. After changing it, run `pnpm sync:functions` so `supabase/functions/_shared/` matches (`pnpm check:functions` fails otherwise).
- `supabase/functions/mcp/tools.ts`: one entry per tool; input schemas come from `packages/db/src/schemas.ts` (`ToolInputs`). Writes pass `await ctx.actor()` as `p_actor`, never a value from the input.

## Tests

```sh
supabase start -x realtime,storage-api,imgproxy,studio,logflare,vector,supavisor,postgres-meta
pnpm test:db          # 635 pgTAP tests
pnpm test             # packages/db (Vitest)
pnpm test:mcp         # Deno: unit tests with a fake client, OAuth integration against the local stack
pnpm typecheck && pnpm lint
pnpm gate <n>         # run before declaring a phase done
```

The OAuth integration test needs the local OAuth server, which `supabase/config.jsonc` enables; restart the stack after changing the config.
