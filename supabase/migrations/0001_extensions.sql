-- 0001 — extensions and schemas (SPEC §2.2)
-- No version is named in `create extension`: Supabase installs its default.

create schema if not exists extensions;
create schema if not exists private;   -- helpers, trigger functions, cron-only functions (§3)
create schema if not exists util;      -- embedding plumbing (§8.2)

revoke all on schema private from public, anon, authenticated, service_role;
revoke all on schema util    from public, anon, authenticated, service_role;

create extension if not exists vector  with schema extensions;  -- pgvector (halfvec, HNSW)
create extension if not exists pg_trgm with schema extensions;  -- trigram decode
create extension if not exists hstore  with schema extensions;  -- util.clear_column (§8.2)
create extension if not exists pg_net  with schema extensions;  -- Postgres → Edge Function
create extension if not exists pg_cron;                          -- creates the cron schema
create extension if not exists pgmq;                             -- creates the pgmq schema
create extension if not exists pgtap   with schema extensions;  -- tests
