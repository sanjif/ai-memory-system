-- 0006 — reminders (SPEC §3)

create table public.reminders (
  id             uuid primary key default gen_random_uuid(),
  owner_id       uuid not null default auth.uid() references auth.users(id),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  updated_by     text not null default 'user' check (updated_by in ('user','claude','chatgpt','system')),
  remind_at      timestamptz not null,
  message        text not null check (btrim(message) <> ''),
  task_id        uuid references public.tasks(id),
  note_id        uuid references public.notes(id),
  agenda_item_id uuid references public.agenda_items(id),
  channel        public.reminder_channel not null default 'dashboard',
  recurrence     text,
  fired_at       timestamptz,
  snoozed_until  timestamptz,
  dismissed_at   timestamptz
);
create index reminders_unfired_idx    on public.reminders (owner_id, remind_at) where fired_at is null;
create index reminders_task_idx       on public.reminders (task_id);
create index reminders_note_idx       on public.reminders (note_id);
create index reminders_agenda_idx     on public.reminders (agenda_item_id);
create trigger set_updated_at before update of remind_at, message, task_id, note_id, agenda_item_id, channel, recurrence, snoozed_until, dismissed_at
  on public.reminders for each row execute function private.set_updated_at();

alter table public.reminders enable row level security;
grant select on public.reminders to authenticated;
create policy "owner reads" on public.reminders
  for select to authenticated using (owner_id = (select auth.uid()));
create policy "known callers only" on public.reminders
  as restrictive for select to authenticated using ((select private.caller_allowed()));
