-- 0002 — enums, system tables, preferences, oauth_clients and the caller helpers (SPEC §3, §4)

create type public.task_status      as enum ('active','waiting','someday','done','cancelled');
create type public.project_status   as enum ('active','paused','completed','cancelled');
create type public.glossary_kind    as enum ('acronym','internal_term','nickname','codename');
create type public.note_kind        as enum ('note','idea','meeting','decision','reference');
create type public.idea_stage       as enum ('seed','exploring','parked','promoted','dropped');
create type public.link_target      as enum ('person','project','task','note');
create type public.reminder_channel as enum ('dashboard');      -- push/email added later (P2)
create type public.capture_source   as enum ('self','transcript','email','message','tracker');

-- ── system tables ────────────────────────────────────────────────────────────

create table public.app_settings (
  key   text primary key,
  value jsonb not null
);
alter table public.app_settings enable row level security;
insert into public.app_settings (key, value) values
  ('clobber_window_minutes', '5'),
  ('dedup_threshold',        '0.85');

create table public.job_runs (
  id            bigint generated always as identity primary key,
  job           text not null,
  started_at    timestamptz not null,
  finished_at   timestamptz,
  rows_affected int,
  error         text
);
create index job_runs_job_started_idx on public.job_runs (job, started_at desc);
alter table public.job_runs enable row level security;

-- ── shared trigger: updated_at moves on content edits only (§3) ──────────────

create function private.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;
revoke execute on function private.set_updated_at() from public, anon, authenticated, service_role;

-- ── oauth_clients ────────────────────────────────────────────────────────────

create table public.oauth_clients (
  id         uuid primary key default gen_random_uuid(),
  owner_id   uuid not null default auth.uid() references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  updated_by text not null default 'user' check (updated_by in ('user','claude','chatgpt','system')),
  client_id  text not null unique,
  actor      text not null check (actor in ('claude','chatgpt')),
  label      text,
  revoked_at timestamptz
);
create index oauth_clients_owner_idx on public.oauth_clients (owner_id);
create trigger set_updated_at before update of client_id, actor, label, revoked_at
  on public.oauth_clients for each row execute function private.set_updated_at();

-- ── preferences ──────────────────────────────────────────────────────────────

create table public.preferences (
  id                      uuid primary key default gen_random_uuid(),
  owner_id                uuid not null default auth.uid() references auth.users(id) unique,
  created_at              timestamptz not null default now(),
  updated_at              timestamptz not null default now(),
  updated_by              text not null default 'user' check (updated_by in ('user','claude','chatgpt','system')),
  me                      text,
  items                   jsonb not null default '[]' check (jsonb_typeof(items) = 'array'),
  timezone                text not null default 'America/New_York',
  reminder_offers_declined int not null default 0,
  offer_reminders         boolean not null default true
);
create trigger set_updated_at before update of me, items, timezone, reminder_offers_declined, offer_reminders
  on public.preferences for each row execute function private.set_updated_at();

-- ── helpers ──────────────────────────────────────────────────────────────────

-- Raise a contract error with a stable code as the message (§4).
create function private.raise_contract(p_code text, p_detail jsonb default null)
returns void
language plpgsql
set search_path = ''
as $$
begin
  if p_detail is null then
    raise exception using message = p_code, errcode = 'P0001';
  else
    raise exception using message = p_code, errcode = 'P0001', detail = p_detail::text;
  end if;
end;
$$;

create function private.app_setting(p_key text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select value from public.app_settings where key = p_key;
$$;

-- True for the sign-in app's own session (no client_id claim) or a mapped, unrevoked client.
create function private.caller_allowed()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when (auth.jwt() ->> 'client_id') is null then true
    else exists (
      select 1 from public.oauth_clients c
      where c.client_id = auth.jwt() ->> 'client_id' and c.revoked_at is null
    )
  end;
$$;

-- Checks who is calling and that p_actor is theirs. Returns the caller's actor.
-- p_actor null = read-only call: only the client check runs.
create function private.assert_caller(p_actor text default null)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_client_id text := auth.jwt() ->> 'client_id';
  v_actor     text;
  v_revoked   timestamptz;
begin
  if auth.uid() is null then
    perform private.raise_contract('NOT_AUTHENTICATED');
  end if;

  if v_client_id is null then
    v_actor := 'user';
  else
    select c.actor, c.revoked_at into v_actor, v_revoked
    from public.oauth_clients c where c.client_id = v_client_id;
    if not found then
      perform private.raise_contract('UNKNOWN_CLIENT');
    end if;
    if v_revoked is not null then
      perform private.raise_contract('CLIENT_REVOKED');
    end if;
  end if;

  if p_actor is not null and p_actor <> v_actor then
    perform private.raise_contract('ACTOR_MISMATCH', jsonb_build_object('expected', v_actor, 'got', p_actor));
  end if;
  return v_actor;
end;
$$;

-- The owner's IANA time zone (default America/New_York).
create function private.owner_timezone(p_owner uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select timezone from public.preferences where owner_id = p_owner), 'America/New_York');
$$;

-- The caller's local calendar date (§4 "What day it is").
create function private.local_today(p_now timestamptz default now())
returns date
language sql
stable
security definer
set search_path = ''
as $$
  select (p_now at time zone private.owner_timezone(auth.uid()))::date;
$$;

-- Grants and RLS (§3)
grant select on public.oauth_clients to authenticated;
grant select on public.preferences   to authenticated;
alter table public.oauth_clients enable row level security;
alter table public.preferences   enable row level security;
create policy "owner reads" on public.oauth_clients
  for select to authenticated using (owner_id = (select auth.uid()));
create policy "known callers only" on public.oauth_clients
  as restrictive for select to authenticated using ((select private.caller_allowed()));
create policy "owner reads" on public.preferences
  for select to authenticated using (owner_id = (select auth.uid()));
create policy "known callers only" on public.preferences
  as restrictive for select to authenticated using ((select private.caller_allowed()));

revoke execute on function private.raise_contract(text, jsonb)   from public, anon, authenticated, service_role;
revoke execute on function private.app_setting(text)             from public, anon, authenticated, service_role;
revoke execute on function private.caller_allowed()              from public, anon, authenticated, service_role;
revoke execute on function private.assert_caller(text)           from public, anon, authenticated, service_role;
revoke execute on function private.owner_timezone(uuid)          from public, anon, authenticated, service_role;
revoke execute on function private.local_today(timestamptz)      from public, anon, authenticated, service_role;

grant usage on schema private to authenticated;
grant execute on function private.caller_allowed(), private.assert_caller(text),
  private.local_today(timestamptz), private.app_setting(text) to authenticated;
