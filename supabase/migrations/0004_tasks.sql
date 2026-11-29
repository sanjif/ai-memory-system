-- 0004 — tasks, task_notes (SPEC §3)

create table public.tasks (
  id              uuid primary key default gen_random_uuid(),
  owner_id        uuid not null default auth.uid() references auth.users(id),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  updated_by      text not null default 'user' check (updated_by in ('user','claude','chatgpt','system')),
  title           text not null check (btrim(title) <> ''),
  context         text,
  status          public.task_status not null default 'active',
  for_person_id   uuid references public.people(id),
  project_id      uuid references public.projects(id),
  due_date        date,
  waiting_since   timestamptz,
  completed_at    timestamptz,
  cancelled_at    timestamptz,
  cancel_reason   text,
  archived_at     timestamptz,
  sort_order      int,
  external_source text,
  external_id     text,
  external_url    text,
  source          public.capture_source not null default 'self',
  embedding       extensions.halfvec(512),
  fts             tsvector generated always as
                    (to_tsvector('english', title || ' ' || coalesce(context,''))) stored,
  check (status <> 'cancelled' or cancel_reason is not null)
);
create unique index tasks_external_uq on public.tasks (owner_id, external_source, external_id)
  where external_source is not null and external_id is not null;
create index tasks_owner_status_due_idx on public.tasks (owner_id, status, due_date);
create index tasks_for_person_idx on public.tasks (for_person_id);
create index tasks_project_idx    on public.tasks (project_id);
create index tasks_fts_gin        on public.tasks using gin (fts);
create index tasks_title_trgm     on public.tasks using gin (title extensions.gin_trgm_ops);
create trigger set_updated_at before update of title, context, status, for_person_id, project_id, due_date,
  waiting_since, completed_at, cancelled_at, cancel_reason, sort_order, external_source, external_id, external_url, source
  on public.tasks for each row execute function private.set_updated_at();

create table public.task_notes (
  id         uuid primary key default gen_random_uuid(),
  owner_id   uuid not null default auth.uid() references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  updated_by text not null default 'user' check (updated_by in ('user','claude','chatgpt','system')),
  task_id    uuid not null references public.tasks(id) on delete cascade,
  body       text not null,
  sort_order int
);
create index task_notes_owner_idx on public.task_notes (owner_id);
create index task_notes_task_idx  on public.task_notes (task_id);
create trigger set_updated_at before update of task_id, body, sort_order
  on public.task_notes for each row execute function private.set_updated_at();

do $$
declare t text;
begin
  foreach t in array array['tasks','task_notes'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('create policy "owner reads" on public.%I for select to authenticated using (owner_id = (select auth.uid()))', t);
    execute format('create policy "known callers only" on public.%I as restrictive for select to authenticated using ((select private.caller_allowed()))', t);
  end loop;
end $$;
