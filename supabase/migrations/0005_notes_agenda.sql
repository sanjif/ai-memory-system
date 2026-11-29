-- 0005 — notes, note_links, agenda_items (SPEC §3)

create table public.notes (
  id          uuid primary key default gen_random_uuid(),
  owner_id    uuid not null default auth.uid() references auth.users(id),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  updated_by  text not null default 'user' check (updated_by in ('user','claude','chatgpt','system')),
  kind        public.note_kind not null default 'note',
  title       text,
  body        text not null check (btrim(body) <> ''),
  stage       public.idea_stage,
  drop_reason text,
  project_id  uuid references public.projects(id),
  source      public.capture_source,
  captured_at timestamptz not null default now(),
  archived_at timestamptz,
  embedding   extensions.halfvec(512),
  fts         tsvector generated always as
                (to_tsvector('english', coalesce(title,'') || ' ' || body)) stored,
  check ((kind = 'idea') = (stage is not null)),
  check (stage is distinct from 'dropped' or drop_reason is not null)
);
create index notes_owner_kind_idx on public.notes (owner_id, kind);
create index notes_project_idx    on public.notes (project_id);
create index notes_fts_gin        on public.notes using gin (fts);
create trigger set_updated_at before update of kind, title, body, stage, drop_reason, project_id, source, captured_at
  on public.notes for each row execute function private.set_updated_at();

create table public.note_links (
  id          uuid primary key default gen_random_uuid(),
  owner_id    uuid not null default auth.uid() references auth.users(id),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  updated_by  text not null default 'user' check (updated_by in ('user','claude','chatgpt','system')),
  note_id     uuid not null references public.notes(id) on delete cascade,
  target_type public.link_target not null,
  target_id   uuid not null,
  removed_at  timestamptz
);
create unique index note_links_live_uq on public.note_links (note_id, target_type, target_id) where removed_at is null;
create index note_links_target_idx on public.note_links (target_type, target_id);
create index note_links_owner_idx  on public.note_links (owner_id);
create trigger set_updated_at before update of note_id, target_type, target_id, removed_at
  on public.note_links for each row execute function private.set_updated_at();

create table public.agenda_items (
  id             uuid primary key default gen_random_uuid(),
  owner_id       uuid not null default auth.uid() references auth.users(id),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  updated_by     text not null default 'user' check (updated_by in ('user','claude','chatgpt','system')),
  person_id      uuid not null references public.people(id),
  body           text not null check (btrim(body) <> ''),
  source_note_id uuid references public.notes(id),
  source_task_id uuid references public.tasks(id),
  discussed_at   timestamptz,
  outcome        text,
  deferred_count int not null default 0,
  sort_order     int
);
create index agenda_items_open_idx       on public.agenda_items (owner_id, person_id) where discussed_at is null;
create index agenda_items_person_idx     on public.agenda_items (person_id);
create index agenda_items_source_note_idx on public.agenda_items (source_note_id);
create index agenda_items_source_task_idx on public.agenda_items (source_task_id);
create trigger set_updated_at before update of person_id, body, source_note_id, source_task_id, discussed_at, outcome, deferred_count, sort_order
  on public.agenda_items for each row execute function private.set_updated_at();

do $$
declare t text;
begin
  foreach t in array array['notes','note_links','agenda_items'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('create policy "owner reads" on public.%I for select to authenticated using (owner_id = (select auth.uid()))', t);
    execute format('create policy "known callers only" on public.%I as restrictive for select to authenticated using ((select private.caller_allowed()))', t);
  end loop;
end $$;
