-- 0015 — reminders (SPEC §4.7)

create function private.get_reminder(p_id uuid)
returns public.reminders
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v public.reminders;
begin
  select * into v from public.reminders where id = p_id and owner_id = auth.uid();
  if not found then
    raise exception using message = 'REMINDER_NOT_FOUND', errcode = 'P0001', detail = jsonb_build_object('id', p_id)::text;
  end if;
  return v;
end;
$$;
revoke execute on function private.get_reminder(uuid) from public, anon, authenticated, service_role;

create function public.snooze_reminder(p_id uuid, p_until timestamptz, p_actor text default 'user')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v reminders;
begin
  perform private.assert_caller(p_actor);
  v := private.get_reminder(p_id);
  if v.dismissed_at is not null then
    perform private.raise_contract('REMINDER_DISMISSED');
  end if;
  if p_until is null or p_until <= now() then
    perform private.raise_contract('SNOOZE_UNTIL_IN_PAST');
  end if;
  update reminders set snoozed_until = p_until, updated_by = p_actor where id = p_id returning * into v;
  return to_jsonb(v);
end;
$$;

create function public.dismiss_reminder(p_id uuid, p_actor text default 'user')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v reminders;
begin
  perform private.assert_caller(p_actor);
  v := private.get_reminder(p_id);
  if v.dismissed_at is null then
    update reminders set dismissed_at = now(), updated_by = p_actor where id = p_id returning * into v;
  end if;
  return to_jsonb(v);
end;
$$;

create function public.update_reminder(p_id uuid, p_patch jsonb, p_actor text default 'user',
                                       p_now timestamptz default now())
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v reminders;
  v_at timestamptz;
begin
  perform private.assert_caller(p_actor);
  perform private.assert_patch_keys(p_patch, array['remind_at','message','recurrence']);
  v := private.get_reminder(p_id);
  if v.dismissed_at is not null then
    perform private.raise_contract('REMINDER_DISMISSED');
  end if;
  if p_patch ? 'message' and coalesce(btrim(p_patch ->> 'message'), '') = '' then
    perform private.raise_contract('REMINDER_MESSAGE_REQUIRED');
  end if;
  if p_patch ? 'remind_at' and p_patch ->> 'remind_at' is null then
    perform private.raise_contract('INVALID_REMINDER', jsonb_build_object('missing', 'remind_at'));
  end if;
  if p_patch ->> 'recurrence' is not null then
    perform private.parse_rrule(p_patch ->> 'recurrence');
  end if;
  v_at := case when p_patch ? 'remind_at' then (p_patch ->> 'remind_at')::timestamptz else v.remind_at end;

  update reminders set
    remind_at  = v_at,
    message    = case when p_patch ? 'message' then p_patch ->> 'message' else message end,
    recurrence = case when p_patch ? 'recurrence' then p_patch ->> 'recurrence' else recurrence end,
    -- moved later than now: it fires again at the new time
    fired_at      = case when p_patch ? 'remind_at' and v_at > p_now then null else fired_at end,
    snoozed_until = case when p_patch ? 'remind_at' and v_at > p_now then null else snoozed_until end,
    updated_by = p_actor
  where id = p_id
  returning * into v;
  return to_jsonb(v);
end;
$$;

-- Read-only: fired, not dismissed, not snoozed into the future.
create function public.due_reminders(p_now timestamptz default now())
returns jsonb
language plpgsql
stable
security invoker
set search_path = public, extensions
as $$
begin
  perform private.assert_caller();
  return coalesce((
    select jsonb_agg(to_jsonb(r) order by r.remind_at)
    from reminders r
    where r.fired_at is not null and r.dismissed_at is null
      and (r.snoozed_until is null or r.snoozed_until < p_now)
  ), '[]'::jsonb);
end;
$$;

-- pg_cron (§8.1): fire due reminders and schedule the next occurrence of repeating ones.
create function private.fire_due_reminders(p_now timestamptz default now())
returns int
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_started timestamptz := clock_timestamp();
  r reminders;
  v_n int := 0;
  v_errors text[] := '{}';
  v_next timestamptz;
begin
  for r in
    select * from reminders
    where fired_at is null and dismissed_at is null and remind_at <= p_now
    order by remind_at
    for update skip locked
  loop
    update reminders set fired_at = p_now where id = r.id;
    v_n := v_n + 1;
    if r.recurrence is not null then
      begin
        v_next := private.next_occurrence(r.remind_at, r.recurrence, private.owner_timezone(r.owner_id));
        insert into reminders (owner_id, remind_at, message, task_id, note_id, agenda_item_id, channel, recurrence, updated_by)
        values (r.owner_id, v_next, r.message, r.task_id, r.note_id, r.agenda_item_id, r.channel, r.recurrence, 'system');
      exception when others then
        v_errors := v_errors || format('reminder %s: %s', r.id, sqlerrm);
      end;
    end if;
  end loop;

  insert into job_runs (job, started_at, finished_at, rows_affected, error)
  values ('fire-reminders', v_started, clock_timestamp(), v_n,
          case when cardinality(v_errors) > 0 then array_to_string(v_errors, E'\n') end);
  return v_n;
end;
$$;

-- pg_cron: waiting tasks older than 7 days with no open reminder get one.
create function private.chase_waiting_tasks(p_now timestamptz default now())
returns int
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_started timestamptz := clock_timestamp();
  v_n int;
begin
  insert into reminders (owner_id, remind_at, message, task_id, updated_by)
  select t.owner_id, p_now, 'Chase: ' || t.title, t.id, 'system'
  from tasks t
  where t.status = 'waiting' and t.archived_at is null and t.waiting_since < p_now - interval '7 days'
    and not exists (select 1 from reminders r where r.task_id = t.id and r.dismissed_at is null);
  get diagnostics v_n = row_count;

  insert into job_runs (job, started_at, finished_at, rows_affected)
  values ('chase-waiting', v_started, clock_timestamp(), v_n);
  return v_n;
end;
$$;

revoke execute on function public.snooze_reminder(uuid, timestamptz, text) from public, anon, authenticated, service_role;
revoke execute on function public.dismiss_reminder(uuid, text) from public, anon, authenticated, service_role;
revoke execute on function public.update_reminder(uuid, jsonb, text, timestamptz) from public, anon, authenticated, service_role;
revoke execute on function public.due_reminders(timestamptz) from public, anon, authenticated, service_role;
revoke execute on function private.fire_due_reminders(timestamptz) from public, anon, authenticated, service_role;
revoke execute on function private.chase_waiting_tasks(timestamptz) from public, anon, authenticated, service_role;
grant execute on function public.snooze_reminder(uuid, timestamptz, text) to authenticated;
grant execute on function public.dismiss_reminder(uuid, text) to authenticated;
grant execute on function public.update_reminder(uuid, jsonb, text, timestamptz) to authenticated;
grant execute on function public.due_reminders(timestamptz) to authenticated;
