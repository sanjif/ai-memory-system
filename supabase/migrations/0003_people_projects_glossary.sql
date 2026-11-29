-- 0003 — people, projects, glossary (SPEC §3)

create table public.people (
  id                  uuid primary key default gen_random_uuid(),
  owner_id            uuid not null default auth.uid() references auth.users(id),
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  updated_by          text not null default 'user' check (updated_by in ('user','claude','chatgpt','system')),
  full_name           text not null check (btrim(full_name) <> ''),
  nicknames           text[] not null check (cardinality(nicknames) > 0),
  role                text,
  team                text,
  reports_to          uuid references public.people(id),
  communication_prefs text,
  body                text,
  is_hot              boolean not null default false,
  last_referenced_at  timestamptz,
  archived_at         timestamptz,
  embedding           extensions.halfvec(512),
  fts                 tsvector generated always as
                        (to_tsvector('english', full_name || ' ' || coalesce(role,'') || ' ' || coalesce(body,''))) stored
);
create index people_owner_idx      on public.people (owner_id);
create index people_reports_to_idx on public.people (reports_to);
create index people_full_name_trgm on public.people using gist (full_name extensions.gist_trgm_ops);  -- GiST: KNN for decode (DECISIONS.md)
create index people_nicknames_gin  on public.people using gin (nicknames);
create index people_fts_gin        on public.people using gin (fts);
create trigger set_updated_at before update of full_name, nicknames, role, team, reports_to, communication_prefs, body
  on public.people for each row execute function private.set_updated_at();

create table public.projects (
  id                 uuid primary key default gen_random_uuid(),
  owner_id           uuid not null default auth.uid() references auth.users(id),
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  updated_by         text not null default 'user' check (updated_by in ('user','claude','chatgpt','system')),
  name               text not null check (btrim(name) <> ''),
  aliases            text[] not null default '{}',
  status             public.project_status not null default 'active',
  summary            text,
  body               text,
  is_hot             boolean not null default false,
  last_referenced_at timestamptz,
  closed_at          timestamptz,
  close_reason       text,
  embedding          extensions.halfvec(512),
  fts                tsvector generated always as
                       (to_tsvector('english', name || ' ' || coalesce(summary,''))) stored,
  check (status not in ('completed','cancelled') or close_reason is not null)
);
create unique index projects_owner_name_uq on public.projects (owner_id, lower(name));
create index projects_name_trgm  on public.projects using gist (name extensions.gist_trgm_ops);
create index projects_aliases_gin on public.projects using gin (aliases);
create index projects_fts_gin     on public.projects using gin (fts);
create trigger set_updated_at before update of name, aliases, status, summary, body, closed_at, close_reason
  on public.projects for each row execute function private.set_updated_at();

create table public.glossary (
  id                 uuid primary key default gen_random_uuid(),
  owner_id           uuid not null default auth.uid() references auth.users(id),
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  updated_by         text not null default 'user' check (updated_by in ('user','claude','chatgpt','system')),
  term               text not null check (btrim(term) <> ''),
  kind               public.glossary_kind not null,
  meaning            text not null check (btrim(meaning) <> ''),
  context            text,
  ref_person_id      uuid references public.people(id),
  ref_project_id     uuid references public.projects(id),
  is_hot             boolean not null default false,
  last_referenced_at timestamptz
);
create unique index glossary_owner_term_uq on public.glossary (owner_id, lower(term));
create index glossary_term_trgm      on public.glossary using gist (term extensions.gist_trgm_ops);
create index glossary_ref_person_idx  on public.glossary (ref_person_id);
create index glossary_ref_project_idx on public.glossary (ref_project_id);
create trigger set_updated_at before update of term, kind, meaning, context, ref_person_id, ref_project_id
  on public.glossary for each row execute function private.set_updated_at();

-- Grants and RLS
do $$
declare t text;
begin
  foreach t in array array['people','projects','glossary'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('create policy "owner reads" on public.%I for select to authenticated using (owner_id = (select auth.uid()))', t);
    execute format('create policy "known callers only" on public.%I as restrictive for select to authenticated using ((select private.caller_allowed()))', t);
  end loop;
end $$;
