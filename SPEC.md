

# AI Memory System — Build Spec for Claude Code
 · 
v1.3 · 2026-11-29 · supersedes v1.2 of 2026-11-28 · derived from `design/prd.md` (PRD, updated 2026-10-24) and `design/memory-system-design.md`. The PRD is the source of truth for what; this spec is the source of truth for how. Section 0 lists the places where this spec knowingly departs from the PRD; if they disagree anywhere else, stop and ask.
The nine changes since v1.2 are listed in .

## 0. How to use this spec
This document is written for Claude Code operating in a fresh working directory with `git`, `gh`, `node` (≥ 22), `pnpm`, Docker (for the local Supabase stack), Deno and the `supabase` CLI v3 or later installed. Node 20 is not enough: supabase-js dropped it on 2026-06-30. Work through the phases in order. Each phase ends with a Gate — a checklist that must pass before the next phase starts. Commit at the end of every numbered step; push at the end of every phase.

### 0.1 Before the first phase
- Install the Supabase agent skills with `npx skills add supabase/agent-skills`. Load `supabase` for any Supabase task and `supabase-postgres-best-practices` before writing a migration, RLS policy, index or function.
- Create `CLAUDE.md` at the repo root (§1.3). It holds the ground rules in §0.3, the repo map from §1.2 and the test commands, so every session starts with them. This spec stays the reference.
- Add a `gate` script (`scripts/gate.ts`, run as `pnpm gate <n>`) that runs the checks of phase `n` from §10 and prints one pass or fail line per check.

### 0.2 Running a phase
Run each phase as one `/goal` in auto mode, with that phase's gate as the condition:
```
/goal The Phase 1 gate in SPEC.md §10 holds: `pnpm gate 1` has been run in this session and printed a pass line for every check. Stop and ask at every ASK marker. Stop after 80 turns.
```

The model that judges the goal reads only the transcript; it runs nothing itself. So a gate counts as passed only when `pnpm gate <n>` has printed its results in the session. At an ASK marker, ask the user and wait for the answer. Never continue on an assumed answer; if the loop would carry on without one, run `/goal clear` and stop.

### 0.3 Ground rules
- Never commit secrets. `.env*` files are gitignored. The Supabase secret key, the Supabase access token, and the OpenAI and Anthropic API keys live only in `.env.local`, Supabase secrets (`supabase secrets set`), Supabase Vault and Vercel env vars. If a step needs a secret, read it from the environment or ask the user — do not paste it into a file that is tracked. The publishable key is not a secret.
- Stop and ask the user at the points marked ⏸ ASK. These are decisions with cost, irreversibility, or external accounts attached (creating a paid resource, choosing a region, connecting an assistant). Everything else, decide and proceed; record the decision in `docs/DECISIONS.md`.
- Changes to the hosted project need the user's approval. Supabase CLI v3 acts on the local stack by default and refuses to change a hosted project unless the command carries `--yes`; it never shows its confirmation prompt to an agent. At each gate, list that phase's hosted commands (`db push`, `config push`, `functions deploy`, `secrets set`), show the list to the user, and run them with `--yes` only after the user approves it. Never set `SUPABASE_YES`.
- Writes go through functions. No code path in the MCP server, the dashboard or the behavior spec may issue `INSERT/UPDATE/DELETE` directly. If you find yourself needing one, add a Postgres function instead.
- Nothing the user stored is hard-deleted by any job or function in this system. `archived_at`, `cancelled_at`, `dropped` — never `DELETE`. The one exception is system logs: the purge job in §8.1 deletes old rows from `cron.job_run_details` and `job_runs`.
- Verify, don't assume. Supabase, the MCP spec, Next.js and both assistants' connector surfaces change quickly. Before implementing §6, §7.3 and §9, fetch the official pages linked in those sections and note the date you checked in `docs/DECISIONS.md`. Where a page contradicts this spec on a name, flag or path, follow the page and record the difference.
- Tests before gates. Every function in §4 has a pgTAP test. Every tool in §6 has an integration test. Gates are "tests pass", not "it looks right".
- One user. The system has a single owner. Keep `owner_id` and RLS, but build no sign-up flow, roles, sharing or per-owner job loops.
- No workarounds for a blocked step. If the OAuth flow (§6.1) or the parity gate (§7.4) cannot be made to pass as written, stop and ask. Do not build a substitute, loosen a test or edit expected results to fit.

### 0.4 Where this spec departs from the PRD
These are decided. Do not stop and ask about them.
 | 
PRD item | 
The PRD says | 
This spec does | 
Why
 | 
P0-1 acceptance | 
A second user's JWT sees zero rows | 
Tests that `anon` sees zero rows and that direct writes as `authenticated` are denied; no second-user test | 
Single-user system, decided 2026-10-25
 | 
P0-6 acceptance | 
20 messages produce the same function calls, in the same order, from both assistants | 
At least 18 of 20 messages pass against an expected call set for both assistants, and every confirm and conflict case passes (§7.4) | 
Two different models rarely produce identical sequences; the safety rules still have to pass every time
 | 
P0-12 and P1-2 | 
No job deletes rows | 
One job deletes system log rows only (`cron.job_run_details`, `job_runs`); nothing the user stored is deleted (§8.1) | 
`pg_cron` never cleans its own run log
 | 
P1-1 | 
Embeddings by trigger → `pg_net` → Edge Function | 
Trigger → `pgmq` queue → `pg_cron` → Edge Function, stored as `halfvec(512)` (§8.2) | 
Supabase's documented pattern, with batching and retries
 | 
P1-5 and Phase 4 | 
Dashboard components in three wrappers: standalone, Claude Artifact, ChatGPT app widget | 
Two wrappers: the dashboard, published as a Claude artifact, and one MCP App served by the MCP server; both reach the data only through the MCP tools (§6.3, §9) | 
Claude and ChatGPT both render MCP Apps; the user chose an artifact dashboard on 2026-11-29, so there is no dashboard web app to run
 | 
System at a glance | 
The dashboard writes under RLS | 
The dashboard writes through the same functions as the assistants, by calling the MCP tools (§3, §9) | 
One place for the clobber guard and the reason rules
 | 
P0-8 | 
The clobber guard covers tasks | 
It covers tasks and notes (§4.3, §4.5). Edits made in the dashboard artifact are recorded as Claude's, so the guard does not separate them from Claude chat (§9) | 
Notes can be edited from v1.3, by either assistant and the dashboard, so the same overwrite risk applies
 | 
Phasing | 
The dashboard is Phase 4 | 
A small Next.js sign-in app (sign-in, consent, assistants, exports) ships in Phase 2; the dashboard itself is a Claude artifact built in Phase 4 (§9) | 
Supabase Auth's OAuth server needs a consent page that the app hosts

## 1. Repository

### 1.1 Create the repo
```
gh auth status                       # must be logged in to the user's personal account
GH_USER=$(gh api user --jq .login)
gh repo create "$GH_USER/ai-memory-system" --private --clone \
  --description "Supabase-backed memory & task system for Claude and ChatGPT (redesign of the productivity plugin)"
cd ai-memory-system
```

⏸ ASK only if `gh auth status` shows an org account rather than the user's personal account, or if `ai-memory-system` already exists.

### 1.2 Layout (pnpm workspaces monorepo)
```
ai-memory-system/
├── README.md
├── CLAUDE.md                    ← ground rules, repo map, test commands (§0.1)
├── SPEC.md                      ← this file
├── docs/
│   ├── prd.md                   ← copy of design/prd.md
│   ├── design-recap.md          ← copy of design/memory-system-design.md
│   ├── DECISIONS.md             ← running log: date, decision, reason
│   └── RUNBOOK.md               ← how to deploy, rotate keys, re-embed, reconnect an assistant
├── supabase/
│   ├── config.jsonc             ← auth.oauth_server, functions.mcp, functions.embed (see below)
│   ├── migrations/              ← numbered SQL, one concern per file
│   ├── functions/
│   │   ├── mcp/                 ← the MCP server (Deno): index.ts, tools/, app/
│   │   ├── embed/               ← the embedding worker (Deno)
│   │   └── _shared/             ← generated copies from packages/db (§5)
│   ├── seed.sql                 ← dev-only sample data (fake people/projects)
│   └── tests/                   ← pgTAP tests
├── packages/
│   ├── db/                      ← generated Supabase types, Zod schemas, typed RPC wrappers, embedding provider
│   ├── behavior-spec/           ← assistant-neutral instruction set + generators
│   │   ├── spec/                ← the single-source behavior docs (markdown + YAML)
│   │   ├── generators/          ← emit the Claude plugin and the ChatGPT instructions
│   │   └── dist/                ← generated; committed so the plugin is installable
│   ├── ui/                      ← shared React components (board, plate, person page)
│   ├── mcp-app/                 ← MCP App wrapper around packages/ui; builds one HTML file
│   └── dashboard-artifact/      ← Claude artifact wrapper around packages/ui; builds dashboard.html
├── apps/
│   └── auth/                    ← small Next.js 16 sign-in app (sign-in, consent, assistants, exports) on Vercel
├── scripts/
│   ├── gate.ts                  ← runs a phase's gate checks (§0.1)
│   ├── parity-test.ts           ← the 20-message parity script (P0-6)
│   ├── fixtures/                ← parity messages and expected call sets (§7.4)
│   └── reembed.ts               ← re-embed all rows after a provider change
├── package.json  pnpm-workspace.yaml  tsconfig.base.json  .gitignore  .env.example
```

There is no `apps/mcp-server`: the MCP server is the Edge Function in `supabase/functions/mcp` (§6).
Supabase config file. Use the file that `supabase init` writes: `config.jsonc` from CLI v3.4.0, `config.toml` before it. Never keep both. This spec shows config as JSONC and calls it "the Supabase config file".
Toolchain: TypeScript 5 strict everywhere; ESLint + Prettier; Vitest for TS unit tests; pgTAP for SQL; Playwright for the sign-in app, the dashboard artifact and the MCP App; Deno for Edge Function code. Node 22 or later. Package manager is pnpm; do not mix in npm/yarn lockfiles.

### 1.3 First commit
`README.md` (one paragraph + link to `docs/prd.md`), `CLAUDE.md`, `SPEC.md`, `docs/*`, workspace config, `.gitignore` (include `.env*`, `!.env.example`, `node_modules`, `.next`, `supabase/.temp`, `supabase/.branches`), `.env.example` listing every variable used anywhere in the repo with a one-line comment each.
```
git add -A && git commit -m "chore: scaffold monorepo, docs, spec" && git push -u origin main
```

## 2. Supabase project

### 2.1 Create the project
```
supabase --version                               # must be 3.x: the flags in this spec are CLI v3
supabase login                                   # opens browser; user completes
supabase orgs list                               # get the personal org id
```

⏸ ASK before running `supabase projects create`: confirm org and region (default: `us-east-1` — user is in US Eastern), and that the project goes on the Pro plan. Pro is required: a Free project is paused after a week without activity, and a paused project stops `pg_cron`, so reminders stop firing. Generate the DB password with `openssl rand -base64 32`, show it to the user once, and tell them to store it in their password manager. Do not write it to the repo.
```
supabase projects create ai-memory-system --org-id <ORG_ID> --region us-east-1 --db-password "$DB_PASSWORD" --yes
supabase link --project-ref <PROJECT_REF>
```

Leave "Automatically expose new tables" off, which is the default for new projects; §3 grants access explicitly. Alternative if the user prefers: the Supabase MCP connector's `create_project` (after `get_cost` → `confirm_cost`). Either path is fine; record which was used.
Once the project exists:
- Access token. ⏸ ASK the user to create a personal access token scoped to this project (Supabase dashboard, account access tokens) and export it as `SUPABASE_ACCESS_TOKEN`. Use it for the CLI, and for the Supabase MCP if that is used during the build, in place of the account-wide login.
- API keys. Use the publishable key (`sb_publishable_…`) and the secret key (`sb_secret_…`). Do not use the legacy `anon` and `service_role` keys anywhere: Supabase is deprecating them by the end of 2026. List the keys with `supabase projects api-keys --remote=<PROJECT_REF>`; if only legacy keys appear, create the new ones under Settings → API Keys. Write `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` and `SUPABASE_SECRET_KEY` into `.env.local` only. The new keys are sent in the `apikey` header, never as `Authorization: Bearer`. See [https://supabase.com/docs/guides/getting-started/migrating-to-new-api-keys]Migrating to new API keys.
- JWT signing keys. Confirm under JWT Signing Keys that the project signs with an asymmetric key (ES256 or RS256). §6 depends on it.

### 2.2 Extensions and schemas (migration `0001_extensions.sql`)
```
create schema if not exists extensions;
create schema if not exists private;                                 -- helpers and cron-only functions (§3)
create extension if not exists vector      with schema extensions;  -- pgvector
create extension if not exists pg_trgm     with schema extensions;  -- trigram decode
create extension if not exists hstore      with schema extensions;  -- util.clear_column (§8.2)
create extension if not exists pg_net      with schema extensions;  -- Postgres → Edge Function
create extension if not exists pg_cron;                              -- creates the cron schema
create extension if not exists pgmq;                                 -- creates the pgmq schema; embedding queue
create extension if not exists pgtap       with schema extensions;  -- tests
```

Verify on the local stack with `select extname, extversion from pg_extension;` — `vector` must be ≥ 0.8 (HNSW, halfvec and iterative index scans). Do not name a version in `create extension`: Supabase has ignored that clause since 2026-08-05 and installs its default version. If `pg_cron` or `pgmq` fails to create on the hosted project, enable it from Dashboard → Database → Extensions and record that in the runbook.
pgvector specifics
- Embedding columns are `halfvec(512)`: OpenAI `text-embedding-3-small` at `dimensions: 512` (PRD decision), stored at 16-bit precision.
- Indexes are HNSW, cosine: `create index ... using hnsw (embedding extensions.halfvec_cosine_ops) with (m = 16, ef_construction = 64);`
- Build HNSW indexes after the tables exist but the migration that creates them is separate (`0007_vector_indexes.sql`) so re-embedding can drop/recreate them independently.
- Set `search_path` to include `extensions` on every function that touches vectors, or fully qualify the operators. Query vectors are cast to `halfvec(512)` before the `<=>` comparison.
- Every function that filters a vector search (`semantic_search`, `hybrid_search`, `related`, `diff_external_tasks`) runs it with `hnsw.iterative_scan` set to `strict_order` for the call: a `set` clause on the function, or `set local` in its body. Closed tasks are archived after 7 days, so "not archived" becomes a selective filter, and without iterative scans an HNSW search can return fewer than `p_limit` rows. See [https://supabase.com/docs/guides/ai/vector-indexes/hnsw-indexes]HNSW indexes.

### 2.3 Local development
`supabase start` for a local stack; `supabase db reset` runs all migrations + `seed.sql`; `supabase test db` runs pgTAP. Under CLI v3 all three act on the local stack unless `--remote` is given. Never pass `--remote` to `db reset` or `test db`. All of §3–§4 is developed locally first. At the Phase 1 gate, after the user approves (ground rule 3), `supabase db push --remote --yes` applies the migrations to the hosted project and `supabase migration list --remote` confirms them. See [https://supabase.com/docs/guides/local-development/cli/migrating-to-v3]Migrating to CLI v3.

## 3. Schema (migrations `0002`–`0006`)
All tables except the two system tables at the end of the list: `id uuid primary key default gen_random_uuid()`, `owner_id uuid not null default auth.uid() references auth.users(id)`, `created_at timestamptz not null default now()`, `updated_at timestamptz not null default now()`, `updated_by text not null default 'user' check (updated_by in ('user','claude','chatgpt','system'))`.
`updated_at` records content edits only. The trigger `private.set_updated_at()` is attached to each table as `before update of <content columns>`. The content columns are every column except the bookkeeping set: `embedding`, `fts`, `is_hot`, `last_referenced_at`, `archived_at` and `fired_at`. So the embedding worker, `decode`, the nightly jobs and `scripts/reembed.ts` leave `updated_at` and `updated_by` alone. The clobber guard (§4.3) and `stale_tasks` both read `updated_at`, and both would misfire if bookkeeping writes moved it.
RLS is enabled on every table with two `select` policies: the owner policy, `owner_id = auth.uid()`, and a restrictive policy that admits only known callers (see Grants and RLS below). There are no write policies, because no write privilege is granted.
Enums:
```
create type task_status    as enum ('active','waiting','someday','done','cancelled');
create type project_status as enum ('active','paused','completed','cancelled');
create type glossary_kind  as enum ('acronym','internal_term','nickname','codename');
create type note_kind      as enum ('note','idea','meeting','decision','reference');
create type idea_stage     as enum ('seed','exploring','parked','promoted','dropped');
create type link_target    as enum ('person','project','task','note');
create type reminder_channel as enum ('dashboard');      -- push/email added later (P2)
create type capture_source as enum ('self','transcript','email','message','tracker');
```

 | 
Table | 
Columns beyond the common set | 
Constraints / indexes
 | 
`people` | 
`full_name text not null`, `nicknames text[] not null`, `role`, `team`, `reports_to uuid → people`, `communication_prefs text`, `body text`, `is_hot bool default false`, `last_referenced_at timestamptz`, `archived_at`, `embedding halfvec(512)`, `fts` | 
`check (cardinality(nicknames) > 0)`; GIN trigram on `full_name`; GIN on `nicknames`; GIN on `fts`
 | 
`projects` | 
`name text not null`, `aliases text[] not null default '{}'`, `status project_status default 'active'`, `summary`, `body`, `is_hot`, `last_referenced_at`, `closed_at`, `close_reason`, `embedding`, `fts` | 
unique `(owner_id, lower(name))`; trigram on `name`; GIN on `aliases`; GIN on `fts`
 | 
`glossary` | 
`term text not null`, `kind glossary_kind not null`, `meaning text not null`, `context`, `ref_person_id → people`, `ref_project_id → projects`, `is_hot`, `last_referenced_at` | 
unique `(owner_id, lower(term))`; trigram on `term`; no embedding column
 | 
`tasks` | 
`title text not null`, `context`, `status task_status default 'active'`, `for_person_id → people`, `project_id → projects`, `due_date date`, `waiting_since timestamptz`, `completed_at`, `cancelled_at`, `cancel_reason`, `archived_at`, `sort_order int`, `external_source`, `external_id`, `external_url`, `source capture_source default 'self'`, `embedding`, `fts` | 
unique `(owner_id, external_source, external_id)` where not null; index `(owner_id, status, due_date)`; `check (status <> 'cancelled' or cancel_reason is not null)`; GIN on `fts`
 | 
`task_notes` | 
`task_id → tasks on delete cascade`, `body text not null`, `sort_order int` | 

 | 
`notes` | 
`kind note_kind not null default 'note'`, `title`, `body text not null`, `stage idea_stage` (null unless `kind='idea'`), `drop_reason`, `project_id → projects`, `source capture_source`, `captured_at timestamptz default now()`, `archived_at`, `embedding`, `fts` | 
GIN on `fts`; `check ((kind='idea') = (stage is not null))`; `check (stage <> 'dropped' or drop_reason is not null)`
 | 
`note_links` | 
`note_id → notes on delete cascade`, `target_type link_target`, `target_id uuid`, `removed_at timestamptz` | 
unique `(note_id, target_type, target_id)` where `removed_at is null`; index `(target_type, target_id)`; a removed link keeps its row (ground rule 5)
 | 
`agenda_items` | 
`person_id uuid not null → people`, `body text not null`, `source_note_id → notes`, `source_task_id → tasks`, `discussed_at timestamptz`, `outcome text`, `deferred_count int default 0`, `sort_order int` | 
index `(owner_id, person_id) where discussed_at is null`
 | 
`reminders` | 
`remind_at timestamptz not null`, `message text not null`, `task_id → tasks`, `note_id → notes`, `agenda_item_id → agenda_items`, `channel reminder_channel default 'dashboard'`, `recurrence text` (RRULE), `fired_at`, `snoozed_until`, `dismissed_at` | 
index `(owner_id, remind_at) where fired_at is null`
 | 
`preferences` | 
`me text`, `items jsonb default '[]'`, `timezone text not null default 'America/New_York'` (an IANA zone name), `reminder_offers_declined int default 0`, `offer_reminders bool default true` | 
unique `(owner_id)`
 | 
`oauth_clients` | 
`client_id text not null`, `actor text not null check (actor in ('claude','chatgpt'))`, `label text`, `revoked_at timestamptz` | 
unique `(client_id)`; one row per connected assistant, written from the consent page (§9) and read by `private.assert_caller` and `private.caller_allowed`
 | 
`app_settings` (system) | 
`key text primary key`, `value jsonb not null`; none of the common columns | 
seeded by its migration with `clobber_window_minutes = 5` and `dedup_threshold = 0.85`; RLS on, no policy, no grant; read through `private.app_setting(key)`; changed only by a migration
 | 
`job_runs` (system) | 
`id bigint generated always as identity primary key`, `job text not null`, `started_at timestamptz not null`, `finished_at timestamptz`, `rows_affected int`, `error text`; none of the common columns | 
index `(job, started_at desc)`; RLS on, no policy, no grant; written by the cron functions (§8.1); rows older than 90 days are purged
Add an index on every foreign-key column that the list above does not already cover; the Performance Advisor reports the ones that are missing (lint 0001).
Every `embedding` column is `halfvec(512)`. The embedding queue is a `pgmq` queue (§8.2), not a table. The four embedded tables each carry a generated `fts` column over the same text their embedding uses, so keyword search reaches a row before it is embedded and whenever its embedding is null:
```
-- notes
fts tsvector generated always as (to_tsvector('english', coalesce(title,'') || ' ' || body)) stored
-- tasks
fts tsvector generated always as (to_tsvector('english', title || ' ' || coalesce(context,''))) stored
-- projects
fts tsvector generated always as (to_tsvector('english', name || ' ' || coalesce(summary,''))) stored
-- people
fts tsvector generated always as (to_tsvector('english', full_name || ' ' || coalesce(role,'') || ' ' || coalesce(body,''))) stored
```

Schemas. `public` holds the tables and the functions an assistant, the dashboard or the sign-in app calls. `private` holds everything else: `assert_caller`, `caller_allowed`, `assert_not_recently_edited`, `app_setting`, `local_today`, the trigger functions, and the functions only `pg_cron` calls (§4.7, §4.8). `util` holds the embedding plumbing (§8.2). Only `public` is in the Data API's exposed schemas, so nothing in `private` or `util` can be reached through `/rest/v1/rpc`. There are no views in `public`.
Grants and RLS (stated in the same migration that creates each table or function). New Supabase projects no longer grant the API roles anything on new `public` tables, and a table without a grant answers error `42501`. Functions are the opposite: a new function starts out executable by PUBLIC. So table access is granted narrowly, and function access is revoked first and then granted from a list:
```
-- every table (the two system tables get the first line only)
alter table public.<table> enable row level security;
grant select on public.<table> to authenticated;
create policy "owner reads" on public.<table>
  for select to authenticated using (owner_id = (select auth.uid()));
create policy "known callers only" on public.<table>
  as restrictive for select to authenticated using ((select private.caller_allowed()));

-- no Realtime publication: the dashboard artifact refreshes instead (§9)

-- every function, in any schema, in the migration that creates it
revoke execute on function <schema>.<fn> from public, anon, authenticated, service_role;

-- then, for each function in §4 that an assistant, the dashboard or the sign-in app calls
grant execute on function public.<fn> to authenticated;

-- and, once, for the four helpers that policies and read-only functions call
grant usage on schema private to authenticated;
grant execute on function private.caller_allowed(), private.assert_caller(text),
  private.local_today(timestamptz), private.app_setting(text) to authenticated;
```

- `anon` gets nothing. `authenticated` gets `select` only, which the read-only functions and the sign-in app's exports need. No `insert`, `update` or `delete` privilege exists for any API role, so every write goes through a function (ground rule 4), from the dashboard and the sign-in app as well as from the assistants.
- The restrictive policy covers what `assert_caller` cannot. OAuth access tokens carry `role: authenticated`, so without it a client that is unmapped or revoked could still read every table through the Data API. `private.caller_allowed()` is `security definer` and returns true when the JWT has no `client_id` (the sign-in app's own session), or when its `client_id` has an `oauth_clients` row with `revoked_at is null`.
- Functions that only `pg_cron` calls, trigger functions and write helpers are granted to no API role, and live in `private`.
- Write functions are `security definer` with `set search_path = public, extensions`. A definer function runs as its owner, which RLS does not restrain, so each one re-asserts `owner_id = auth.uid()` in its body and starts with `private.assert_caller(p_actor)` (§4).
- Read-only functions are `security invoker`: they run as the caller, so both policies apply to everything they read. They start with `private.assert_caller()`, so a revoked client gets an error and not an empty result.
- The Security Advisor reports lint 0029 (a definer function that `authenticated` can execute) for each write function. That is expected: record it in `docs/DECISIONS.md` and leave the functions as they are. Any other security finding is a defect (§10).
- The embedding worker connects over `SUPABASE_DB_URL`, so `service_role` needs no grants either.
See [https://supabase.com/changelog/45329-breaking-change-tables-not-exposed-to-data-and-graphql-api-automatically]the Data API grants change, [https://supabase.com/docs/guides/auth/oauth-server/token-security]Token security and RLS and [https://supabase.com/docs/guides/observability/advisors]Advisors.

## 4. Postgres functions (migration `0008_functions.sql`, one file per group)
Write functions: `language plpgsql security definer set search_path = public, extensions`; they take `p_actor text default 'user'`, which sets `updated_by`. Read-only functions, marked as such below: `language plpgsql security invoker set search_path = public, extensions`. Both raise `exception ... using errcode = 'P0001'` with a stable message string on contract violations so the MCP layer can map them to tool errors.
Who is calling. Every function granted to `authenticated` starts with `private.assert_caller(p_actor)`; read-only functions call `private.assert_caller()`. The helper is `security definer`, so it can read `oauth_clients` whatever the caller's policies allow. It reads the `client_id` claim from `auth.jwt()`:
- No `client_id`: the caller is the sign-in app's own session, and `p_actor` must be `'user'`.
- A `client_id`: it must have a row in `oauth_clients` with `revoked_at is null`, and `p_actor` must equal that row's `actor`. The MCP server passes that actor (§6.1) and cannot claim another.
- Violations raise `UNKNOWN_CLIENT`, `CLIENT_REVOKED` or `ACTOR_MISMATCH`.
Two functions manage that table and are refused when the JWT carries a `client_id`, so only the sign-in app can call them (the dashboard artifact cannot, because it calls through Claude's OAuth client): `map_oauth_client(p_client_id, p_actor, p_label)` and `revoke_oauth_client(p_client_id)`.
What day it is. "Overdue", "due this week" and "the last 7 days" are measured on the owner's local date, `private.local_today()`, which is `(now() at time zone preferences.timezone)::date`. Measured in UTC, tomorrow's tasks would become today's at 7 pm Eastern. Every function that depends on the date or time takes `p_now timestamptz default now()` so tests can fix the clock; the MCP tools and the dashboard never pass it.

### 4.1 Decode and hot cache
```
decode(p_tokens text[]) returns jsonb
-- { matches: [{token, type: 'person'|'project'|'glossary', id, display, confidence: 'exact'|'trigram'}],
--   gaps: [token] }
```

Resolution order per token: exact (case-insensitive) on `people.nicknames`/`full_name`, `projects.name`/`aliases`, `glossary.term`; then trigram `similarity() > 0.6` picking the best single match; else gap. Side effect: `last_referenced_at = now()` on every matched row, which makes this a write function; it does not move `updated_at` (§3). Must handle 50 tokens in one call in under 50 ms on 1k-row tables.
```
hot_cache() returns jsonb
-- { generated_at, me, timezone, preferences, people:[{id, full_name, nicknames, role, open_agenda_count}],
--   projects:[{id, name, aliases, status, summary}], glossary:[{term, kind, meaning}],
--   due_reminders:[...], overdue_tasks:[...], due_this_week:[...], stale_seeds:[...] }
```

Read-only. Returns `is_hot` rows (cap 30 people, 30 terms, all active projects) plus triage lists, with `overdue_tasks` and `due_this_week` measured on the local date. One call; one round trip.
```
set_preferences(p_patch jsonb, p_actor text default 'user') returns jsonb   -- the preferences row after the change
```

Write function; it creates the owner's single `preferences` row if there is none. Accepted keys: `me` (text), `items` (a JSON array, replaced whole), `timezone` (must be a name in `pg_timezone_names`, else `INVALID_TIMEZONE`) and `offer_reminders` (boolean; setting it to true also resets `reminder_offers_declined` to 0). Any other key, `reminder_offers_declined` included, raises `UNKNOWN_PREFERENCE`. A new `timezone` applies from the next call: tasks keep their `due_date`, and reminders keep their absolute `remind_at`.

### 4.2 Capture
```
capture(p_payload jsonb, p_actor text) returns jsonb
```

Payload schema (also exported as a Zod schema in `packages/db` and used by the MCP tool):
```
{
  "source": "self|transcript|email|message",
  "confirmed": true,                      // required true when source != 'self'
  "notes":   [{ "tmp_id":"n1", "kind":"meeting", "title":"", "body":"", "stage":null, "project_id":null,
                "links":[{"target_type":"person","target_id":"…"}] }],
  "tasks":   [{ "tmp_id":"t1", "title":"", "context":"", "status":"active", "for_person_id":null,
                "project_id":null, "due_date":"2026-10-30", "note_tmp_id":"n1" }],
  "agenda_items": [{ "person_id":"…", "body":"", "note_tmp_id":"n1" }],
  "reminders": [{ "remind_at":"2026-10-30T13:00:00Z", "message":"", "task_tmp_id":"t1", "recurrence":null }]
}
```

One transaction. `tmp_id` references resolve to real ids. Rejects with `CAPTURE_UNCONFIRMED` when `source != 'self' and confirmed is not true` (P0-7 enforced in the DB, not only in the prompt). Returns `{ note_ids, task_ids, agenda_item_ids, reminder_ids }`. Any failure rolls back everything (P0-4). `due_date` is a local calendar date and `remind_at` carries an offset: the assistant resolves "tomorrow" and "9am" in the `timezone` that `hot_cache` returns.

### 4.3 Tasks
 | 
Function | 
Contract
 | 
`complete_task(p_id uuid, p_actor text)` | 
sets `done`, `completed_at`; clobber-guarded
 | 
`cancel_task(p_id, p_reason text, p_actor)` | 
`reason` required (`CANCEL_REASON_REQUIRED`); sets `cancelled`, `cancelled_at`, `cancel_reason`
 | 
`set_task_status(p_id, p_status task_status, p_actor)` | 
`waiting` sets `waiting_since`; leaving `waiting` clears it; cannot set `done`/`cancelled` here (use the dedicated functions)
 | 
`update_task(p_id, p_patch jsonb, p_actor)` | 
patch of title/context/due_date/for_person_id/project_id/sort_order; clobber-guarded
 | 
`my_plate() returns jsonb` | 
read-only; overdue → due this week → waiting → rest, excluding archived, measured on the local date
 | 
`stale_tasks(p_days int default 30) returns setof tasks` | 
read-only; active tasks with no content edit in `p_days`, or no context, or overdue on the local date
 | 
`diff_external_tasks(p_source text, p_incoming jsonb) returns jsonb` | 
read-only; returns `new`, `matched` (each with `incoming`, `task_id`, `score` and a `method` of `id`, `vector` or `trigram`) and `missing` task ids; match by `external_id`, then cosine ≥ `private.app_setting('dedup_threshold')` (default 0.85), then trigram ≥ 0.5
Clobber guard (P0-8): a helper `private.assert_not_recently_edited(p_table, p_id, p_actor)` raises `RECENT_EDIT_CONFLICT` with `{updated_by, updated_at}` in the detail when `updated_at > now() - interval '5 minutes'` and `updated_by <> p_actor`. The window is read with `private.app_setting('clobber_window_minutes')` (default 5). The helper contains no dynamic SQL: `p_table` is matched against the guarded tables in a static `case` (`tasks`, per P0-8, and `notes`, from v1.3), and an unknown name raises. Because `updated_at` moves only on content edits (§3), the embedding worker, `decode` and the nightly jobs never trip the guard. Pass `p_force boolean default false` to bypass after the assistant has surfaced the conflict and the user said "overwrite".

### 4.4 Projects, people, glossary
 | 
Function | 
Contract
 | 
`upsert_person(p jsonb, p_actor)` | 
`nicknames` required and non-empty; merges arrays on update; returns row
 | 
`merge_people(p_keep uuid, p_drop uuid, p_actor)` | 
re-points tasks, agenda_items, note_links, glossary refs; marks dropped row `archived_at`; never deletes
 | 
`upsert_project(p jsonb, p_actor)` | 
unique on name; aliases merged
 | 
`close_project(p_id, p_status project_status, p_reason, p_open_task_policy text, p_actor)` | 
status ∈ {completed, cancelled}; reason required; policy ∈ {`cancel`,`someday`} applied to open tasks in the same transaction; notes stay linked
 | 
`upsert_glossary(p jsonb, p_actor)` | 
unique on term; `meaning` required

### 4.5 Notes, ideas, search
 | 
Function | 
Contract
 | 
`set_idea_stage(p_note_id, p_stage idea_stage, p_reason text, p_actor)` | 
`parked` → inserts a revisit reminder (+14d default); `promoted` → creates a project from the idea title, re-links the idea's notes to it, returns project id; `dropped` requires reason; invalid transitions raise `INVALID_STAGE_TRANSITION`
 | 
`update_note(p_id uuid, p_patch jsonb, p_actor, p_force boolean default false)` | 
patch of `title`, `body`, `project_id` and `kind`; `stage` changes only through `set_idea_stage`, and `kind` cannot move to or from `idea` (`INVALID_KIND_CHANGE`); an empty `body` raises `NOTE_BODY_REQUIRED`; an archived note raises `NOTE_ARCHIVED` (restore it first); unknown keys raise `UNKNOWN_FIELD`; clobber-guarded. A `title` or `body` change re-queues the embedding through the §8.2 triggers
 | 
`archive_note(p_id, p_actor)` | 
sets `archived_at`; idempotent; the note leaves default search and `related`, its links stay, and an agenda item or reminder that points at it is untouched
 | 
`restore_note(p_id, p_actor)` | 
clears `archived_at`; idempotent
 | 
`link_note(p_note_id, p_target_type link_target, p_target_id uuid, p_actor)` | 
adds a link, or clears `removed_at` on a removed one; the target must exist and belong to the owner (`LINK_TARGET_NOT_FOUND`); idempotent
 | 
`unlink_note(p_note_id, p_target_type, p_target_id, p_actor)` | 
sets `removed_at` on the link; never deletes the row; a missing link raises `LINK_NOT_FOUND`
 | 
`stale_seeds(p_days int default 30)` | 
read-only; `kind='idea' and stage='seed' and captured_at < now()-p_days` with their linked notes/tasks counts
 | 
`semantic_search(p_query_embedding halfvec(512), p_limit int, p_include_archived bool default false)` | 
read-only; over notes/tasks/projects/people; returns `{type,id,title,snippet,score}`; iterative scan on (§2.2)
 | 
`hybrid_search(p_query text, p_query_embedding halfvec(512), p_limit int, ...)` | 
read-only; over the same four tables: RRF of `fts` rank and cosine, Supabase's documented pattern, with iterative scan on; `p_query_embedding` may be null, and a row with no embedding is ranked on full text alone
 | 
`related(p_type, p_id, p_limit)` | 
read-only; everything linked to a person/project/task via FKs and `note_links` whose `removed_at` is null, leaving out archived notes, plus top-k semantic neighbours
The caller computes the query embedding and passes the vector: the MCP server uses the provider module from §8.2, and the dashboard searches through the search tool. SQL never calls out for embeddings on the read path.

### 4.6 Agenda
 | 
Function | 
Contract
 | 
`add_agenda_item(p_person_id, p_body, p_source_note_id, p_source_task_id, p_actor)` | 
person required
 | 
`agenda_for(p_person_id) returns jsonb` | 
read-only; returns `open_items` (oldest first, flagged when `deferred_count` ≥ 3), `open_tasks`, `waiting_tasks` and `last_meeting_note`
 | 
`close_agenda_items(p_person_id, p_discussed uuid[], p_outcomes text[], p_deferred uuid[], p_actor)` | 
arrays must be equal length; sets `discussed_at`/`outcome`; increments `deferred_count` on deferred
 | 
`drop_agenda_item(p_id, p_reason, p_actor)` | 
sets `discussed_at`, and `outcome` to `dropped: <reason>`
 | 
`stale_agenda_items()` | 
read-only; deferred ≥ 3 or open > 60 days

### 4.7 Reminders
 | 
Function | 
Contract
 | 
`snooze_reminder(p_id, p_until timestamptz, p_actor)` | 

 | 
`dismiss_reminder(p_id, p_actor)` | 
sets `dismissed_at`
 | 
`update_reminder(p_id uuid, p_patch jsonb, p_actor)` | 
patch of `remind_at`, `message` and `recurrence` (null removes the repeat); `recurrence` is checked with the same RRULE parser as `fire_due_reminders` (`INVALID_RECURRENCE`); an empty `message` raises `REMINDER_MESSAGE_REQUIRED`; a dismissed reminder raises `REMINDER_DISMISSED`; unknown keys raise `UNKNOWN_FIELD`. Moving `remind_at` later than `p_now` clears `fired_at` and `snoozed_until`, so the reminder fires again at the new time. Not clobber-guarded
 | 
`due_reminders()` | 
read-only; `fired_at is not null and dismissed_at is null and (snoozed_until is null or snoozed_until < now())`
 | 
`private.fire_due_reminders()` | 
called by pg_cron: sets `fired_at` on due unfired rows; for rows with `recurrence`, inserts the next occurrence (RRULE parsed in SQL for a `FREQ` of `DAILY`, `WEEKLY` or `MONTHLY` with `INTERVAL`, `BYDAY`; anything else raises and is logged, not silently dropped). The next occurrence is stepped on the owner's local clock: convert `remind_at` to `preferences.timezone` for the row's owner, add the interval, convert back. A 9:00 reminder then stays at 9:00 when the clocks change
 | 
`private.chase_waiting_tasks()` | 
pg_cron: for `waiting` tasks with `waiting_since < now()-7d` and no open reminder, insert one

### 4.8 Lifecycle (called by pg_cron, §8.1)
 | 
Function | 
Contract
 | 
`private.refresh_hot_set()` | 
`is_hot = true` for top 30 people and top 30 glossary terms by `last_referenced_at` within 60 days; all `active` projects hot; everything else false; rows on completed/cancelled projects demoted
 | 
`private.archive_closed_tasks()` | 
`archived_at = now()` where `status in ('done','cancelled')` and `coalesce(completed_at,cancelled_at) < now()-7d` and `archived_at is null`
 | 
`private.purge_job_logs()` | 
deletes `cron.job_run_details` rows older than 7 days and `job_runs` rows older than 90 days; the only deletes in the system (ground rule 5)
The first two write bookkeeping columns only, so they do not move `updated_at`.

### 4.9 Export and dashboard reads
`export_tasks_md()` and `export_hot_md()` are read-only and return `text` in the stock plugin formats exactly (see `docs/design-recap.md` §"task-management" and §"memory-management"). Done section = last 7 days on the local date. Cancelled tasks render as `- [x] ~~Title~~ (date, cancelled: reason)`.
The dashboard artifact (§9) reaches the data only through MCP tools, so it needs list reads that no assistant workflow needed before. All are read-only and `security invoker`, start with `private.assert_caller()`, and page with `p_limit int default 50` and `p_before timestamptz` (on `updated_at`):
```
list_tasks(p_statuses task_status[] default null, p_project_id uuid default null, p_limit int, p_before timestamptz) returns jsonb
list_notes(p_kind note_kind default null, p_stage idea_stage default null, p_include_archived boolean default false, p_limit int, p_before timestamptz) returns jsonb
get_note(p_id uuid) returns jsonb                     -- the note, its live links (removed_at is null) and its updated_by
list_people(p_limit int, p_before timestamptz) returns jsonb   -- with open agenda counts
list_projects(p_include_closed boolean default false, p_limit int, p_before timestamptz) returns jsonb
list_glossary(p_limit int, p_before timestamptz) returns jsonb
list_reminders(p_include_fired boolean default false, p_include_dismissed boolean default false, p_limit int, p_before timestamptz) returns jsonb
get_preferences() returns jsonb
```

`list_tasks` with closed statuses and `list_projects(p_include_closed => true)` serve the archive view; each closed row carries its reason. Every row includes `updated_at` and `updated_by`, so the dashboard can show who changed it last. Tests (§4.10): each returns only the owner's rows, `list_notes` hides archived notes unless asked, and `get_note` omits removed links.

### 4.10 Tests (pgTAP, `supabase/tests/*.sql`)
One file per section above. Minimum cases, mirroring PRD acceptance criteria:
- Grants and RLS: `anon` can read no table and execute no function; as `authenticated`, direct `insert`, `update` and `delete` are denied on every table, and `select` returns the owner's rows. There is no second-user test (§0.4).
- Function privileges: for every function in `public`, `private` and `util`, listed from `pg_proc`, `anon` and `service_role` can execute none, and `authenticated` can execute exactly the allow-list: the §4 functions an assistant, the dashboard or the sign-in app calls, plus the four `private` helpers named in §3. A new function that is not on the list fails this test until it is added on purpose.
- Caller checks: a JWT with an unmapped `client_id` raises `UNKNOWN_CLIENT`; a revoked one raises `CLIENT_REVOKED`; a mapped client passing the other assistant's actor raises `ACTOR_MISMATCH`; `map_oauth_client` is refused when the JWT carries a `client_id`. A JWT with an unmapped or revoked `client_id` also selects zero rows from every table.
- `updated_at`: writing `embedding`, `last_referenced_at`, `is_hot` or `archived_at` leaves `updated_at` and `updated_by` unchanged; editing `title` moves both; a `decode` hit on a person does not change that person's `updated_at`.
- Local date: with `timezone = 'America/New_York'` and `p_now = 2026-12-02 01:30 UTC` (8:30 pm on 1 December in New York), a task due 2026-12-01 is not in `overdue_tasks`. A weekly reminder at 09:00 New York time on 2027-03-08 produces 09:00 New York time on 2027-03-15, across the clock change of 2027-03-14.
- `people.nicknames` empty → rejected. `glossary (owner_id, term)` duplicate → rejected. Enums reject unknown values.
- `decode('{JK}')` with JK as nickname → person match, no gap, `last_referenced_at` bumped; unknown token → gap; trigram match on a one-letter typo.
- `capture`: note + task + reminder → 3 rows + links; invalid reminder → zero rows; `source='transcript', confirmed=false` → `CAPTURE_UNCONFIRMED`.
- Clobber: update within 5 min by other actor → `RECENT_EDIT_CONFLICT`; at 6 min → succeeds; `p_force` bypasses; an unknown table name passed to the helper raises.
- `cancel_task` without reason → rejected; cancelled task absent from `stale_tasks` and `chase_waiting_tasks`.
- `my_plate` returns its four groups in order and leaves out archived tasks.
- `close_project(policy=cancel)` cancels active tasks in the same transaction; `note_links` still resolve.
- `set_idea_stage`: seed→parked creates reminder; →promoted creates project and relinks; dropped without reason rejected; seed→promoted directly is allowed; parked→seed rejected.
- Search: a task whose `embedding` is null is found by a word in its title; `hybrid_search` with a null query vector returns full-text matches from all four tables.
- `fire_due_reminders`: weekly RRULE produces next row; snoozed row not returned by `due_reminders`.
- `update_reminder`: moving a fired reminder to a later time clears `fired_at` and it fires again; `FREQ=HOURLY` raises `INVALID_RECURRENCE`; a dismissed reminder raises `REMINDER_DISMISSED`.
- Notes: `update_note` by the other actor within 5 min raises `RECENT_EDIT_CONFLICT` and `p_force` bypasses; changing `kind` to `idea` raises `INVALID_KIND_CHANGE`; a `body` edit nulls `embedding` and moves `updated_at`; `archive_note` leaves the row and its links in place and removes it from `hybrid_search` (unless archived rows are included) and from `related`; `restore_note` brings it back; `unlink_note` then `link_note` on the same target leaves one row with `removed_at` null; a link to another owner's row or a missing id raises `LINK_TARGET_NOT_FOUND`.
- `set_preferences`: `timezone = 'Mars/Base'` raises `INVALID_TIMEZONE`; `reminder_offers_declined` raises `UNKNOWN_PREFERENCE`; setting `timezone = 'Europe/London'` changes what `private.local_today()` returns at a fixed `p_now`; with no row present it creates one.
- `refresh_hot_set`: exactly 30 hot people when 40 exist; stale ones demoted.
- `archive_closed_tasks`: 8-day-old done task gets `archived_at`, row still present.
- `purge_job_logs`: an 8-day-old `cron.job_run_details` row and a 91-day-old `job_runs` row are gone; the row counts of every user table are unchanged.
- Embedding queue (§8.2): inserting a note sends one message to `embedding_jobs`; updating its `body` nulls `embedding` and sends another; updating only `archived_at` sends none.
- `export_tasks_md` output parses with the stock plugin's regex (port the parser from the stock `dashboard.html` into `scripts/stock-parser.ts` and assert round-trip).

## 5. `packages/db` — types and typed client
- `supabase gen types typescript > packages/db/src/database.types.ts` reads the local stack; regenerate on every migration, and CI fails if the file is stale. At a gate, `supabase gen types typescript --remote` must produce the same file. `--linked` is deprecated in CLI v3.
- `rpc.ts`: one typed wrapper per function in §4 that is granted to `authenticated`, taking a `SupabaseClient` and returning parsed results. Zod schemas for `capture` payload and every function's JSON return, shared with the MCP server and the UI.
- `embedding.ts`: the embedding provider module (§8.2). It is runtime-neutral: plain `fetch`, with the key passed in.
- Error mapping: Postgres `P0001` messages → a `DbContractError` with `code` (`CAPTURE_UNCONFIRMED`, `RECENT_EDIT_CONFLICT`, `CANCEL_REASON_REQUIRED`, `UNKNOWN_CLIENT`, …) and `detail`.
- Edge Functions cannot import pnpm workspace packages. `pnpm sync:functions` copies `database.types.ts`, the Zod schemas and `embedding.ts` into `supabase/functions/_shared/`, and CI fails if the copies are stale. A `deno.json` import map in each function maps bare `zod` to `npm:zod@^4`, so one source file serves Node and Deno.

## 6. `supabase/functions/mcp` — the assistant access layer (P0-5)
Stack: one Supabase Edge Function (Deno), reached at `https://<project-ref>.supabase.co/functions/v1/mcp` and scaffolded from Supabase's MCP Server block:
```
npx shadcn@latest add https://supabase.com/library/r/mcp.json
```

The block adds `supabase/functions/mcp` with the MCP handler, the auth middleware, a `whoami` tool, and one file per tool registered in `tools/index.ts`. Take package names, versions and handler wiring from the block as installed, not from this spec, and record them in `docs/DECISIONS.md`. As of the launch post it uses the official MCP TypeScript SDK, `@supabase/middleware@1` (`pipeline`) and `@supabase/server@1` (`withOAuthProtectedResource`, `withSupabase`). There is no Vercel app for the MCP server, and this function's code uses no Supabase secret key: it acts only with the caller's token. Do not use the `@supabase/server` Hono adapter, which is removed on 2026-12-01.
Read first (ground rule 6): [https://supabase.com/blog/give-your-supabase-app-its-own-mcp-server]the launch post, [https://supabase.com/docs/guides/auth/oauth-server/mcp-authentication]MCP authentication, [https://supabase.com/docs/guides/auth/oauth-server/getting-started]Getting started with the OAuth 2.1 server and [https://supabase.com/docs/guides/auth/oauth-server/token-security]Token security and RLS. Where they disagree, the installed block wins, then these pages. The [https://supabase.com/docs/guides/ai-tools/byo-mcp]Deploy MCP servers guide still describes an unauthenticated server and says auth support is coming soon: use it only for serving and testing the function locally.
⏸ ASK if the OAuth flow cannot be made to work as written after following those pages, whether locally, with Claude or with ChatGPT (ground rule 9). The OAuth server is in beta and this spec has no fallback: do not build a custom authorization server or a shared-secret path.

### 6.1 Auth — Supabase Auth is the OAuth 2.1 server
Target: every tool call runs as the signed-in user under RLS, and each assistant holds its own grant.
- Signing keys. `withSupabase` verifies tokens against the project's JWKS and rejects legacy HS256 tokens, so the project must sign with ES256 or RS256 (§2.1).
- Config. Add the block below to the Supabase config file (§1.2) and push it with `supabase config push --yes` after approval. `verify_jwt` is `false` because the function verifies tokens itself, and the gateway would otherwise block the unauthenticated discovery request. The OAuth server is in beta and available on all plans.
- Consent page. Supabase does not host one. The sign-in app serves `/oauth/consent` (§9). Supabase redirects there with an `authorization_id`; the page shows the client, its redirect host and the scopes it asks for, and calls `supabase.auth.oauth.approveAuthorization` or `denyAuthorization`. On approval it also records which assistant the client is, with `map_oauth_client` (§4).
- Handler. The code below shows the shape: keep the block's own handler wiring and add the `actorFor` step. `withOAuthProtectedResource()` serves the protected-resource metadata and adds a `WWW-Authenticate` header to 401 responses, which is how a client finds the sign-in. `withSupabase({ auth: 'user' })` verifies the token and passes the handler a Supabase client scoped to that user. Tools call the §4 functions through that client with `supabase.rpc(...)`.
- Actor. OAuth access tokens carry a `client_id` claim. `actorFor` reads it from the already-verified token and looks up its `actor` in `oauth_clients`; the result is passed as `p_actor` on every write. The database repeats the check in `private.assert_caller`, so a client cannot write as the other assistant.
- Separate grants. Claude and ChatGPT each register themselves through dynamic client registration and receive their own `client_id`. To revoke one, set `revoked_at` on its `oauth_clients` row from the sign-in app's assistants page (§9). The database enforces it at once, for function calls (`assert_caller`) and for table reads (the restrictive policy, §3), and the other assistant is untouched. Then delete that client under Authentication → OAuth Apps so its refresh token stops working too.
- Registration window. With dynamic registration on, any client can register itself with the project. Keep `allow_dynamic_registration` true only while connecting an assistant (§7.3). Once both clients are mapped, set it to false and push the config; this is on the Phase 2 approval list. To reconnect an assistant later, turn it on, connect, and turn it off again (`docs/RUNBOOK.md`). If an assistant can no longer sign in while it is off, turn it back on and record what happened.
```
{
  "auth": {
    "site_url": "https://<sign-in-app-host>",        // the consent page's origin (§9)
    "oauth_server": {
      "enabled": true,
      "authorization_url_path": "/oauth/consent",
      "allow_dynamic_registration": true            // true only while connecting an assistant (item 7)
    }
  },
  "functions": {
    "mcp":   { "verify_jwt": false },
    "embed": { "verify_jwt": false }              // §8.2
  }
}
```

The key names are those of the config reference; in `config.toml` they are `[auth]`, `[auth.oauth_server]`, `[functions.mcp]` and `[functions.embed]`. Check the layout of the file the CLI generated before editing it.
```
Deno.serve(
  pipeline(
    [withOAuthProtectedResource(), withSupabase<Database>({ auth: 'user' })],
    async (req, { supabase }) => {
      const actor = await actorFor(req, supabase)        // 'claude' | 'chatgpt'
      return createMcpHandler(() => buildServer(supabase, actor)).fetch(req)
    }
  )
)
```

### 6.2 Tools (names are the contract; the behavior spec references them verbatim)
 | 
Tool | 
Maps to | 
Notes
 | 
`whoami` | 
from the block | 
returns the user id and the mapped actor; use it to check a new connection
 | 
`hot_cache` | 
`hot_cache()` | 
call once per session
 | 
`decode` | 
`decode(tokens[])` | 

 | 
`capture` | 
`capture(payload)` | 
`p_actor` comes from the caller's client (§6.1), never from the tool input
 | 
`complete_task`, `cancel_task`, `set_task_status`, `update_task` | 
§4.3 | 
`RECENT_EDIT_CONFLICT` surfaces as a structured error the assistant must show, with a `force` arg
 | 
`my_plate` | 
`my_plate()` | 
read-only
 | 
`stale_tasks`, `stale_seeds`, `stale_agenda_items` | 
§4 | 

 | 
`diff_external_tasks` | 
§4.3 | 
embeds incoming titles first
 | 
`search` | 
embed the query in-process → `hybrid_search` | 
`include_archived` flag; until Phase 3 sets `OPENAI_API_KEY` it passes a null vector and ranks on full text across all four tables
 | 
`related` | 
`related()` | 

 | 
`upsert_person`, `upsert_project`, `upsert_glossary`, `merge_people`, `close_project` | 
§4.4 | 

 | 
`set_idea_stage` | 
§4.5 | 

 | 
`update_note`, `archive_note`, `restore_note`, `link_note`, `unlink_note` | 
§4.5 | 
`update_note` returns `RECENT_EDIT_CONFLICT` like the task tools, with a `force` arg
 | 
`set_preferences` | 
§4.1 | 
changes only the keys passed
 | 
`add_agenda_item`, `agenda_for`, `close_agenda_items`, `drop_agenda_item` | 
§4.6 | 

 | 
`snooze_reminder`, `dismiss_reminder`, `update_reminder` | 
§4.7 | 

 | 
`show_plate`, `show_board`, `show_person`, `show_project` | 
the same reads as `my_plate`, `related` and `agenda_for` | 
render tools: they carry the MCP App resource (§6.3); added in Phase 4
 | 
`list_tasks, list_notes, get_note, list_people, list_projects, list_glossary, list_reminders, get_preferences` | 
§4.9 | 
read-only lists for the dashboard artifact (§9); both assistants can call them too
Each tool: Zod input schema (from `_shared`), a concise description written for an LLM caller, `annotations.readOnlyHint` on read tools, idempotent where possible. Return JSON, not prose. Tool errors carry `code` and a one-line `user_message`. The function is stateless and has no channel back to the client, so MCP sampling is unavailable: a tool that needs more input returns a message asking for it.

### 6.3 MCP App and resources
One UI resource, `ui://memory/app`, with MIME type `text/html;profile=mcp-app`. It is the single-file build of `packages/mcp-app` (§9), which the build writes into `supabase/functions/mcp/app/html.ts` as a string constant. Only the four render tools declare it, through `_meta.ui.resourceUri`. Data tools do not, so a host does not redraw the iframe on every call. Each render tool also returns its data as JSON text, so a host that draws no UI still answers the request. Read [https://blog.modelcontextprotocol.io/posts/2026-01-26-mcp-apps/]MCP Apps and [https://developers.openai.com/apps-sdk/mcp-apps-in-chatgpt]MCP Apps in ChatGPT before building it.
Also expose `memory://hot` (the hot cache rendered as markdown) and `memory://plate` as MCP resources, for clients that pre-load resources.

### 6.4 Tests
Vitest integration tests in `supabase/functions/mcp/tests`, run against the local stack (`supabase start`, `supabase functions serve mcp`) with `pnpm test:mcp`:
- A request with no token gets `401` with a `WWW-Authenticate` header that points at the metadata URL.
- Set-up: create two OAuth clients with `supabase.auth.admin.oauth.createClient` (the local secret key, in test code only), run the authorization-code flow with PKCE for each as the owner, and map them to `claude` and `chatgpt`. Call every tool with each token.
- A row written through one client is returned through the other, with the right `updated_by`.
- Revoking one client makes its next call fail with `CLIENT_REVOKED` while the other still works; an unmapped client gets `UNKNOWN_CLIENT`.
- A token from an unmapped client reads zero rows from `/rest/v1/tasks`, and so does a token from a revoked one.
- `capture` with `source=transcript, confirmed=false` is rejected.
- The clobber conflict round-trip (`conflict → force → success`), for `update_task` and for `update_note`.
- `supabase/functions/mcp` contains no reference to a secret or service-role key (a grep in the gate script).
`pnpm test:mcp` is part of the Phase 2 gate. For a manual check, run `npx -y @modelcontextprotocol/inspector`, choose Streamable HTTP and enter the local endpoint; the sign-in app must be running so the consent page loads.

### 6.5 Deploy
After approval (ground rule 3): `supabase config push --yes`, then `supabase functions deploy mcp --yes`. The sign-in app with the consent page must already be live at the Auth Site URL (§9). Add the endpoint URL to `docs/RUNBOOK.md`. Once both assistants are connected (§7.3), push the config again with `allow_dynamic_registration` false. If the project later gets a custom domain, set `MCP_AUTH_ISSUER` and pass it to `withOAuthProtectedResource` as `authorizationServer`. ⏸ ASK before the first deploy (it creates a public endpoint).

## 7. `packages/behavior-spec` — one spec, two packages (P0-6)

### 7.1 Source (`spec/`)
Assistant-neutral markdown + a small YAML of tool names. Sections, each stated as rules the assistant follows, with examples:
- `00-session-start.md` — call `hot_cache` once; render due reminders, overdue tasks, stale seeds/agenda as the opening triage; decode against the hot cache for the rest of the session; fall back to assistant memory (10 names + preferences) only if the tool is unavailable.
- `10-decode-loop.md` — extract shorthand tokens → hot cache → `decode` → for each gap ask "what does X mean?" once, then `upsert_person/project/glossary`; never guess silently; never ask about a term already in the glossary.
- `20-intake-triage.md` — classification rules (verb + owner → task; "what if / we could" → idea seed; record of what happened → meeting/decision note; date or "remind me" → reminder; "next time I see X / ask X about / bring up with X" → agenda item); build one `capture` payload per message; resolve dates and times in the `timezone` that `hot_cache` returns.
- `30-confirm-before-insert.md` — anything whose source is a transcript, email or someone else's message is shown as a proposed list and written only after the user confirms (`confirmed: true`); self-dictated goes straight in.
- `40-task-triage.md` — "what's on my plate" ordering; overdue / 30-day / context-less triage; cancel requires a reason; waiting items get a chase reminder; offer a reminder for any dated item unless `offer_reminders` is false.
- `50-agenda.md` — capture, prep brief ("I'm meeting Tom in 10 minutes" → one `agenda_for` call → one reply with all four parts), post-meeting recap mapping with confirmation.
- `60-ideas.md` — stage transitions, the session-start review of stale seeds with a recommendation each; nothing changes stage without the user.
- `65-corrections.md` — when the user corrects something already stored ("that's wrong", "change X to Y", "forget that"), find it with `search` or `related` and fix it in place with `update_note`, `update_task` or `update_reminder`, never by capturing a duplicate; "forget" or "delete" means `archive_note`, after naming the note and getting a yes; nothing is deleted. Change preferences with `set_preferences` only when the user asks, including "stop offering reminders" (`offer_reminders: false`) and a new time zone.
- `70-conflicts.md` — on `RECENT_EDIT_CONFLICT` show who/when and ask before `force`.
- `80-sync.md` — `/update`: fetch tracker tasks → `diff_external_tasks` → present the diff table → `capture` only confirmed new ones.

### 7.2 Generators (`generators/`)
`pnpm --filter behavior-spec build` emits two packages. Both are generated; CI fails if `dist/` is out of date with `spec/`.
Claude: `dist/claude/ai-memory/`, a plugin in the standard layout, so the skills and the connector install together:
```
ai-memory/
├── .claude-plugin/plugin.json   ← name "ai-memory", displayName, version, description, author, license
├── .mcp.json                    ← the connector (below)
├── skills/start/SKILL.md
├── skills/update/SKILL.md
├── skills/task-management/SKILL.md
├── skills/memory-management/SKILL.md
└── README.md                    ← what it does, how to use it, what data it sends
```

```
{ "mcpServers": { "memory": { "type": "http", "url": "https://<project-ref>.supabase.co/functions/v1/mcp" } } }
```

Every file verb from the stock plugin is replaced by the MCP tool names. Keep the stock skills' interactive wording where the PRD says "preserved verbatim". Only the manifest goes inside `.claude-plugin/`. Put no secrets in `.mcp.json`, and add no top-level `bin/` directory, because claude.ai and Cowork will not install a plugin that has one. The build also writes `dist/claude/ai-memory.zip` with the folder as its single top-level entry, and CI runs `claude plugin validate dist/claude/ai-memory`. See [https://claude.com/docs/plugins/build]Plugin structure and testing.
ChatGPT: `dist/chatgpt/instructions.md` — Custom GPT / project instructions (≤ 8,000 chars; the generator fails the build if longer) plus `dist/chatgpt/README.md` with the connector registration steps (§7.3).

### 7.3 Registration
Dynamic registration must be on while these steps run (§6.1, item 7).
- Claude: in claude.ai, go to Customize > Plugins > Add > Upload plugin and select `ai-memory.zip`. On the plugin's Connectors tab, connect `memory`: sign in, approve on the consent page and confirm the client as Claude. The skills and the connector then work in chat and in Cowork. In Claude Code, load the same folder with `claude --plugin-dir dist/claude/ai-memory`; its sign-in returns to a loopback address, so the consent page asks which assistant it is (§9).
- ChatGPT: any plan that offers developer mode, which ChatGPT requires for a custom MCP connector; OpenAI decides which plans include it, so check the current page rather than assuming a plan. In developer mode, add the MCP URL as a connector and complete the same sign-in, confirming the client as ChatGPT. Then create a project or GPT with `dist/chatgpt/instructions.md`. The menu path changes often; follow OpenAI's current page on connecting an MCP server.
⏸ ASK the user to perform both — they are interactive and need the user's accounts. Afterwards call `whoami` from each assistant to confirm the mapped actor, then close the registration window (§6.1, item 7).

### 7.4 Parity script (`scripts/parity-test.ts`)
20 shorthand messages (`scripts/fixtures/messages.json`, covering every section of §7.1), each with an expected call set (`scripts/fixtures/expected.json`) written from the §7.1 rules before the first run. This replaces the PRD's "same calls in the same order" test (§0.4).
- Set-up. ⏸ ASK for `ANTHROPIC_API_KEY` and `OPENAI_API_KEY` in `.env.local`; the runs cost a small amount. Record the two model names in `docs/DECISIONS.md`. The API models stand in for the apps, so the script checks the two instruction packages, not the apps themselves.
- Run. The script lists the tools from the local MCP function, gives them to each model as function tools with that assistant's generated instructions as the system prompt, and executes each call against the local endpoint with that assistant's test token (§6.4). It resets the database to `seed.sql` before every run. Each message runs three times per assistant.
- Compare. A run is reduced to a call set. Write calls are compared in order, by tool name and structural arguments: record kinds, linked person and project ids, status, dates, `source` and `confirmed`. Free text (titles, bodies, messages) is ignored. Read calls are compared as a set of tool names.
- Pass. A message passes for an assistant when at least two of its three runs match the expected call set. The gate needs at least 18 of the 20 messages to pass for both assistants. Every message from `30-confirm-before-insert` and `70-conflicts` must pass for both: those two are safety rules.
- Failing. Log each miss in `docs/DECISIONS.md` with both transcripts. Below the threshold, fix the behavior spec and rerun; if it still fails, stop and ask (ground rule 9). Do not loosen the comparison, and do not change `expected.json` without recording why.

## 8. Automation — pg_cron and Edge Functions

### 8.1 pg_cron jobs (migration `0009_cron.sql`)
```
select cron.schedule('fire-reminders',     '* * * * *',  $$select private.fire_due_reminders()$$);
select cron.schedule('chase-waiting',      '0 * * * *',  $$select private.chase_waiting_tasks()$$);
select cron.schedule('nightly-hot-set',    '15 7 * * *', $$select private.refresh_hot_set()$$);      -- 07:15 UTC
select cron.schedule('nightly-archive',    '20 7 * * *', $$select private.archive_closed_tasks()$$);
select cron.schedule('purge-job-logs',     '30 7 * * *', $$select private.purge_job_logs()$$);
select cron.schedule('process-embeddings', '10 seconds', $$select util.process_embeddings()$$);
```

These functions run with no signed-in user, so they live in `private` and are granted to no API role (§3). With one owner there is no per-owner loop: each acts on every row and copies `owner_id` from the row it derives from (the reminder being repeated, the task being chased). Log each run of the first five to `job_runs` (§3); `process-embeddings` logs errors only. Schedules are in UTC; anything that depends on the owner's day reads `preferences.timezone` inside the function (§4).
Log purge. `pg_cron` never cleans `cron.job_run_details`, and the 10-second job alone adds about 8,600 rows a day. `purge-job-logs` deletes rows older than 7 days there and rows older than 90 days in `job_runs`. These are the only deletes in the system (ground rule 5). See [https://supabase.com/docs/guides/cron/quickstart]Cron quickstart.

### 8.2 Embeddings — queue, cron and worker
Follow Supabase's [https://supabase.com/docs/guides/ai/automatic-embeddings]automatic embeddings guide and keep its object names (migration `0010_embeddings.sql`). Three points below differ from the guide and are marked.
Queue. `select pgmq.create('embedding_jobs');`
The `util` schema. `util.project_url()` reads the Vault secret `project_url`. `util.invoke_edge_function(name, body, timeout_milliseconds)` posts to `<project_url>/functions/v1/<name>` through `pg_net`. `util.queue_embeddings()` is the trigger function that sends a job naming the row, its content function and its embedding column. `util.process_embeddings(batch_size, max_requests, timeout_milliseconds)` reads jobs and posts them in batches. `util.clear_column()` nulls a column from a `before update` trigger. Every `util` function has execute revoked from the API roles (§3).
Per table. One immutable content function and three triggers for each embedded table:
 | 
Table | 
Content function returns | 
Text columns watched
 | 
`notes` | 
title and body | 
`title`, `body`
 | 
`tasks` | 
title and context | 
`title`, `context`
 | 
`projects` | 
name and summary | 
`name`, `summary`
 | 
`people` | 
full name, role and body | 
`full_name`, `role`, `body`
The `after insert` trigger and the `after update of <text columns>` trigger call `util.queue_embeddings('<content_fn>', 'embedding')`. A `before update of <text columns>` trigger calls `util.clear_column('embedding')`, so a stale vector is never searched. Until the new vector arrives the row is still found by full text (§3).
Cron. `process-embeddings` runs every 10 seconds and posts up to 10 batches of 10 jobs to the `embed` function. A job is deleted from the queue only when its embedding has been written; a failed one reappears after the visibility timeout.
Retry cap (not in the guide). Before posting, `util.process_embeddings` moves any message whose `read_ct` is above 5 out of the queue with `pgmq.archive` and writes a `job_runs` error row, so a row that cannot be embedded stops retrying.
Authenticating the call (differs from the guide). The guide forwards the `Authorization` header of the current PostgREST request, which a cron job does not have. Here `util.invoke_edge_function` sends the project's secret key in the `apikey` header, read from the Vault secret `secret_key`. The `embed` function sets `verify_jwt` to `false` in the Supabase config file (§6.1) and is wrapped in `withSupabase({ auth: 'secret' })`, so it accepts nothing else.
Row ids (differs from the guide). The guide's worker validates `id` as a number. These tables use `uuid` keys, so the Zod schema takes a uuid string.
Worker (`supabase/functions/embed`). Validate the batch with Zod. For each job: select the row over `SUPABASE_DB_URL`, apply the content function, call the provider module, write the vector, then `pgmq.delete` the job. Each job has its own try/catch, and the response is `{ completedJobs, failedJobs }`.
Provider module (`embedding.ts`, §5). Two implementations: `openai` (`text-embedding-3-small`, `dimensions: 512`, the default) and `gte-small` (`Supabase.ai`, 384 dimensions). The second needs a different column width, so it is a documented fallback that requires `scripts/reembed.ts`, not a runtime toggle. The `EMBEDDING_PROVIDER` secret selects one.
Query time. The MCP function calls the provider module directly and store nothing.
Acceptance. An embedding is populated within 30 s of insert, and writing it does not move the row's `updated_at` (§3). Editing a note's body nulls and refills it. A job that has failed five times is archived. The glossary has no embedding. After a provider change, `scripts/reembed.ts` nulls every embedding and re-queues every row, also without moving `updated_at`.

### 8.3 Secrets
```
supabase secrets set OPENAI_API_KEY=… EMBEDDING_PROVIDER=openai --yes
```

The two Vault secrets are created once per environment in the SQL editor or `psql`, never in a migration file, because migrations are committed:
```
select vault.create_secret('https://<project-ref>.supabase.co', 'project_url');
select vault.create_secret('<secret key>', 'secret_key');
```

All three statements change the hosted project, so they belong on the Phase 3 approval list (ground rule 3). On the local stack, the test set-up creates the same two Vault secrets from `.env.local`.

## 9. The sign-in app, the dashboard artifact and the MCP App (P1-4, P0-11, P1-5)
The interface has three parts. A small Next.js app on Vercel holds only what Supabase Auth needs a real web page for. The dashboard is a Claude artifact that reaches the data through the user's `memory` connector. The MCP App shows the same screens inside a chat. The dashboard and the MCP App share `packages/ui`.

### 9.1 `apps/auth` — the sign-in app (Phase 2)
Stack: Next.js 16 App Router (scaffold with `create-next-app@latest` and record the version), TypeScript, Tailwind, shadcn/ui, `@supabase/ssr` for Auth (email OTP by default; Google if the user wants it). The client is configured with `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY`. Writes go through `packages/db` RPC wrappers (the grants in §3 allow nothing else). There is one account: create the owner, then turn new sign-ups off in the Auth settings.
Next.js 16 has been the current major since 2025-10-21. Two of its changes touch this app: request params are async, and the middleware file is now `proxy.ts`. Read the [https://nextjs.org/blog/next-16]Next.js 16 release notes first (ground rule 6).
Why this part stays a web app. Supabase redirects the browser to the consent page during an assistant's OAuth flow, and the page needs the owner's own Supabase session to approve, map and revoke clients: `map_oauth_client` and `revoke_oauth_client` refuse any JWT that carries a `client_id` (§4). An artifact cannot be that redirect target, and its calls go through Claude's OAuth client. Supabase Edge Functions do not serve HTML pages on the default domain; confirm this on Supabase's current page and record it in `docs/DECISIONS.md` (ground rule 6).
 | 
Route | 
Content
 | 
`/auth/login` | 
Email OTP sign-in; afterwards returns the user to a validated relative `next` path
 | 
`/oauth/consent` | 
From the OAuth Consent block (`npx shadcn@latest add @supabase/oauth-consent-nextjs`); if the block targets an older Next.js, adapt it and do not downgrade. Shows the client's name, its redirect host and its scopes, with approve and deny. How the assistant is chosen is set out below. On approve, the choice is saved with `map_oauth_client`. A signed-out visitor goes to `/auth/login` and back; `proxy.ts` must let unauthenticated requests reach this route
 | 
`/settings/assistants` | 
Lists `oauth_clients` with actor, label and status; Revoke calls `revoke_oauth_client`
 | 
`/api/tasks.md`, `/api/memory/hot.md` | 
`text/markdown` from `export_tasks_md()` / `export_hot_md()`; authenticated by the session cookie only. There is no export token in v1
 | 
`/` | 
Links to the dashboard artifact (its URL from `docs/RUNBOOK.md`) and to `/settings/assistants`; nothing else
Choosing the assistant on the consent page. The client's self-declared name is shown but never decides anything, because any client can call itself Claude.
- The Claude or ChatGPT choice is preselected only when the redirect host is on the allow-list in `apps/auth/lib/assistant-hosts.ts`.
- For a loopback redirect (Claude Code, the MCP Inspector) the page asks the user which assistant it is.
- For any other host the page shows a warning and offers no assistant choice. The client stays unmapped, so it can call no function and read no table (§3).
- Seed the allow-list with the redirect hosts Claude and ChatGPT use for connectors, taken from each vendor's current connector documentation (ground rule 6), and record them in `docs/DECISIONS.md`. Do not guess them.
Why there is no export token. A token-only request has no signed-in user, so the export functions would return nothing under the §3 grants. A token kept in `preferences` would also be returned to both assistants by `hot_cache`.
Tests: Playwright — sign in; walk the consent page with a test client on an allow-listed host and assert the `oauth_clients` row; walk it again with a client on an unlisted host and assert the warning and that no row is written; revoke a client on `/settings/assistants` and assert its next call fails with `CLIENT_REVOKED`; load `/api/tasks.md` and run it through `scripts/stock-parser.ts`.
Deploy: Vercel project `ai-memory-auth` on Node 22 or later; env: `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` only. Set the Auth Site URL to the Vercel URL and add it to the redirect allow-list. ⏸ ASK before the first production deploy, which happens in Phase 2.

### 9.2 `packages/dashboard-artifact` — the dashboard (Phase 4)
What it is. One self-contained HTML file, the Vite single-file build of a React entry that mounts `packages/ui`, published as a private Claude artifact. It holds no data and no keys. Every read and write is a call to the user's `memory` connector through the artifact `mcp` capability, so it runs under the user's Claude grant, through the same functions, RLS and clobber guard as Claude chat.
Capabilities. Declare `mcp` and nothing else:
```
{ "mcp": { "servers": [ { "server": "<the memory connector's display name in claude.ai>",
  "tools": ["whoami", "my_plate", "list_tasks", "set_task_status", "complete_task", "cancel_task", "update_task",
            "list_people", "agenda_for", "close_agenda_items", "drop_agenda_item",
            "list_projects", "related", "close_project", "list_glossary", "upsert_glossary",
            "list_notes", "get_note", "update_note", "archive_note", "restore_note", "link_note", "unlink_note", "set_idea_stage",
            "list_reminders", "update_reminder", "snooze_reminder", "dismiss_reminder",
            "get_preferences", "set_preferences", "search"] } ] } }
```

The `tools` list is exactly what the views call; a tool missing from it is refused. Take `server` from claude.ai after §7.3 and record it in `docs/DECISIONS.md`. Before writing the adapter, read the artifact runtime's type definitions for the `mcp` capability (ground rule 6), and take argument names from each tool's own input schema, never from memory.
Data adapter. `ArtifactAdapter` implements `DataAdapter` (`{ rpc, subscribe }`). `rpc(tool, input)` calls the tool once and returns its payload. `subscribe(tool, input, fn)` uses the capability's watch call with a 60-second refetch interval. After every write, refresh the views it touches. Each view shows how old its data is. There is no Realtime.
Views (hash routes inside the one page):
 | 
View | 
Reads | 
Writes
 | 
Plate | 
`my_plate`, `list_reminders` (the bell) | 
`complete_task`, `snooze_reminder`, `dismiss_reminder`
 | 
Board | 
`list_tasks` | 
`set_task_status`, `complete_task`, `cancel_task` (a "Cancelled" drop zone asks for the reason), `update_task`
 | 
People | 
`list_people`, `agenda_for` | 
`close_agenda_items`, `drop_agenda_item`
 | 
Projects | 
`list_projects`, `related` | 
`close_project` (reason and open-task policy)
 | 
Glossary | 
`list_glossary` | 
`upsert_glossary`
 | 
Notes | 
`list_notes` (show-archived toggle), `get_note` | 
`update_note`, `archive_note`, `restore_note`, `link_note`, `unlink_note`
 | 
Ideas | 
`list_notes` with kind `idea` | 
`set_idea_stage` (seed/exploring/parked/promoted/dropped board)
 | 
Reminders | 
`list_reminders` | 
`update_reminder`, `snooze_reminder`, `dismiss_reminder`
 | 
Preferences | 
`get_preferences` | 
`set_preferences` (name, IANA time zone picker, reminder offers, standing items)
 | 
Archive | 
`list_tasks` with closed statuses, `list_projects` with closed ones | 
none; reasons shown, filter completed vs cancelled and by project
 | 
Search | 
`search` with an include-archived toggle | 
none
Errors. `RECENT_EDIT_CONFLICT` shows who changed the record and when, and offers Overwrite, which resends with `force`. When the `mcp` capability is unavailable or the viewer has not allowed the connector, show one message saying to connect `memory` in claude.ai and allow it for this artifact, and stop there. Retry only errors the runtime marks retryable.
Who an edit is recorded as. The calls go through Claude's OAuth client, so every dashboard write has `p_actor = 'claude'` and `updated_by = 'claude'`. The clobber guard therefore separates dashboard edits from ChatGPT's but not from Claude chat's (§0.4). The sign-in app is the only writer that records `user`. Keep `p_actor` coming from the client (§6.1); do not add a tool argument that overrides it.
Where it opens. claude.ai on the web and the Claude desktop app, signed in as the owner, with the `memory` connector connected. It does not open in ChatGPT or in a plain browser tab. Behavior in the Claude mobile app is unconfirmed: check it at the Phase 4 gate and record the result.
Publishing. `pnpm --filter dashboard-artifact build` writes `dist/dashboard.html`. A Claude Code session publishes that file with its Artifact tool, titled "AI Memory dashboard", with the capabilities above; later builds republish to the same URL. Record the URL in `docs/RUNBOOK.md`. Keep the artifact private and never put data or keys in the file. ⏸ ASK before the first publish.
Tests: Playwright loads `dist/dashboard.html` with a stub `window.claude` whose `mcp` capability answers from fixtures. Assert that the plate renders from `my_plate`; dragging a task to Waiting calls `set_task_status`; editing a note calls `update_note`, and a `RECENT_EDIT_CONFLICT` reply shows the overwrite prompt; changing a reminder's time calls `update_reminder`; setting the time zone calls `set_preferences`; and an unavailable capability shows the connect message. The real check in claude.ai is part of the Phase 4 gate (§10).

### 9.3 Shared components and the MCP App
Shared components (`packages/ui`) — `PlateList`, `TaskBoard`, `PersonPage`, `ProjectPage`, `NoteEditor`, `ReminderList`, `PreferencesForm`, `ReminderBell`, each taking a `DataAdapter` interface (`{ rpc, subscribe }`) so the same component runs in two wrappers: the dashboard artifact and the MCP App. No component code is duplicated between them.
MCP App (`packages/mcp-app`). A thin React entry that mounts the shared components with an adapter built on `@modelcontextprotocol/ext-apps`: `App.connect()`, first data from `ontoolresult`, writes and refreshes through `callServerTool`. There is no Realtime inside the iframe, so it refreshes after each write and on demand. It builds to one self-contained HTML file (Vite single-file build), which the MCP function serves as `ui://memory/app` (§6.3). The same file renders in Claude and in ChatGPT: there is no ChatGPT-only widget. Use only the shared `ui/*` bridge; any host-specific API needs feature detection and a fallback. Build the dashboard artifact first; the MCP App comes after the Phase 4 gate checks for the dashboard pass. Rendering is confirmed for Claude on web and desktop and for ChatGPT, not for the Claude mobile app, which is one more reason every render tool also answers in text.
MCP App tests: load the built HTML with a stub host that speaks the `ui/*` bridge, assert it renders a `show_plate` result, and assert that completing a task issues a `callServerTool` for `complete_task`.

## 10. Phases and gates
 | 
Phase | 
Steps | 
Gate (all must be true)
 | 
1 — Storage | 
§0.1 set-up · §1 repo · §2 project + extensions · §3 schema and grants · §4 functions · §4.10 tests · §5 types | 
`supabase test db` green on the local stack, including the function-privilege allow-list; after approval, `supabase db push --remote --yes` applied and `supabase migration list --remote` shows nothing pending; on the hosted project `anon` reads nothing and direct writes as `authenticated` are denied on every table; `vector` ≥ 0.8 and `pgmq` present; `gen types` output matches the committed file; pushed to GitHub
 | 
2 — Access + behavior | 
§9 sign-in app (sign-in, consent, assistants, export) · §6 MCP function · §7 behavior spec, plugin and ChatGPT instructions · §7.3 registration (user) · §7.4 parity | 
`pnpm test:mcp` green; a call with no token returns 401 with the discovery header; both assistants complete OAuth through the consent page, and a row written from one is read by the other with the right `updated_by`; revoking one client stops its function calls and its table reads and leaves the other working; dynamic registration is off on the hosted project once both clients are mapped; `claude plugin validate` passes; parity script: at least 18 of 20 messages pass for both assistants, including every confirm and conflict case (§7.4); `/api/tasks.md` round-trips through the stock parser
 | 
3 — Automation | 
§8.1 cron · §8.2 embeddings · §8.3 secrets · P1-2/P1-3 lifecycle · P1-7 dedup | 
A reminder due at T has `fired_at` by T+60 s with no session open and appears in the next `hot_cache()`; nightly job reshapes the hot set; new note embedded in under 30 s without moving its `updated_at`; a job that fails five times is archived; `search` returns a "what we charge" note for "pricing" and finds a task by a word in its title; `purge-job-logs` is scheduled
 | 
4 — Surface | 
§9 dashboard artifact · P1-6 triage · P1-8 agenda UI · then the MCP App and its render tools · then the morning brief (P2) once real data exists | 
Playwright green for the sign-in app and the artifact build; the dashboard artifact opens in claude.ai with the memory connector allowed; drag-and-drop status visible to both assistants on the next call; an assistant write shows in the dashboard artifact on refresh, and within 60 s without one; Archive filters work; a note edited or archived in the dashboard artifact is returned that way by `search` from both assistants; "show my plate" renders the MCP App in Claude and in ChatGPT, and completing a task there calls `complete_task`
At every gate:
- Run `pnpm gate <n>` so the results are in the transcript (§0.2).
- Get approval for the phase's hosted commands (ground rule 3) and run them.
- Run the Security and Performance Advisors against the hosted project, with the Supabase MCP's `get_advisors` or on the Advisors page if the MCP is not connected, and paste the findings into the session. No ERROR-level finding may remain. List each WARN in `docs/DECISIONS.md` with a reason; lint 0029 on the write functions is expected (§3).
- Update the `README.md` status table and `docs/RUNBOOK.md`, tag `v0.<phase>.0`, push.
Morning brief (P2). Build it as a Claude cloud scheduled task (formerly a routine), created at claude.ai/code/routines or with `/schedule`, running daily. Include the `memory` connector and remove the others. The prompt calls `hot_cache`, then `related` for each due item, and drafts the follow-ups. Scheduled tasks run at most once an hour and are in research preview, so check the current [https://code.claude.com/docs/en/routines.md]scheduled tasks page first. ⏸ ASK before creating it.

## 11. Things that are deliberately out of scope (do not build)
From the PRD's non-goals: multi-user/workspaces (keep `owner_id` the only tenancy key; don't denormalize it in ways that block a future `workspace_id`), glossary embeddings, two-way markdown sync, a native mobile app, write-back to the external tracker, push/email delivery (keep `reminder_channel` an enum so it can grow), Custom GPT Actions/OpenAPI. Also out since v1.1: a separately hosted MCP server, a ChatGPT-only widget (the MCP App covers ChatGPT), and any second user or sign-up flow. Also out as of v1.2: a personal export token, views in `public`, and a custom authorization server or shared-secret path if the OAuth flow gives trouble. Also out as of v1.3: a dashboard web app beyond the sign-in app, Supabase Realtime, and opening the dashboard outside Claude. If the user asks for any of these mid-build, add it to `docs/PARKING-LOT.md` and continue.

## 12. Open items for the user (ask when reached, not up front)
- Supabase org and region, and confirmation of the Pro plan (§2.1).
- A personal access token scoped to the project (§2.1).
- Sign-in app: email OTP is the default; a Google OAuth client only if wanted (§9).
- `ANTHROPIC_API_KEY` and `OPENAI_API_KEY` for the parity script in Phase 2 (§7.4). The same OpenAI key serves embeddings from Phase 3 (§8.3).
- Whether the external tracker for `/update` is Linear, Jira, Asana or none for now — determines the P1-7 fixture format; default is "none, fixture-only".
- Approval of each gate's hosted commands (ground rule 3) and of each first production deploy (§6.5, §9).
- Connecting Claude and ChatGPT, and confirming each client on the consent page (§7.3).
- Creating the morning-brief scheduled task (§10).
- The time zone, only if it is not `America/New_York`, which is the default in `preferences.timezone` (§3). From v1.3 it can be changed later with `set_preferences`.
- That the user's ChatGPT plan offers developer mode (§7.3).
- Publishing the dashboard artifact, and allowing it to use the memory connector the first time it opens (§9).