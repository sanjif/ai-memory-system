-- 0017 — hot cache, exports and the dashboard's list reads (SPEC §4.1, §4.9). All read-only.

create function public.hot_cache(p_now timestamptz default now())
returns jsonb
language plpgsql
stable
security invoker
set search_path = public, extensions
as $$
declare
  v_today date;
  v_prefs jsonb;
begin
  perform private.assert_caller();
  v_today := private.local_today(p_now);
  v_prefs := public.get_preferences();
  return jsonb_build_object(
    'generated_at', p_now,
    'me', v_prefs -> 'me',
    'timezone', v_prefs -> 'timezone',
    'local_date', v_today,
    'preferences', jsonb_build_object(
      'items', v_prefs -> 'items',
      'offer_reminders', v_prefs -> 'offer_reminders',
      'reminder_offers_declined', v_prefs -> 'reminder_offers_declined'),
    'people', coalesce((
      select jsonb_agg(jsonb_build_object('id', p.id, 'full_name', p.full_name, 'nicknames', p.nicknames, 'role', p.role,
             'open_agenda_count', (select count(*) from agenda_items a where a.person_id = p.id and a.discussed_at is null))
             order by p.last_referenced_at desc nulls last)
      from (select * from people where is_hot and archived_at is null
            order by last_referenced_at desc nulls last limit 30) p), '[]'::jsonb),
    'projects', coalesce((
      select jsonb_agg(jsonb_build_object('id', pr.id, 'name', pr.name, 'aliases', pr.aliases, 'status', pr.status,
             'summary', pr.summary) order by pr.name)
      from projects pr where pr.status = 'active' or pr.is_hot), '[]'::jsonb),
    'glossary', coalesce((
      select jsonb_agg(jsonb_build_object('term', g.term, 'kind', g.kind, 'meaning', g.meaning) order by g.term)
      from (select * from glossary where is_hot order by last_referenced_at desc nulls last limit 30) g), '[]'::jsonb),
    'due_reminders', public.due_reminders(p_now),
    'overdue_tasks', coalesce((
      select jsonb_agg(to_jsonb(t) - 'embedding' - 'fts' order by t.due_date)
      from tasks t where t.status in ('active', 'waiting') and t.archived_at is null and t.due_date < v_today), '[]'::jsonb),
    'due_this_week', coalesce((
      select jsonb_agg(to_jsonb(t) - 'embedding' - 'fts' order by t.due_date)
      from tasks t where t.status in ('active', 'waiting') and t.archived_at is null
        and t.due_date between v_today and v_today + 6), '[]'::jsonb),
    'stale_seeds', public.stale_seeds(30, p_now)
  );
end;
$$;

-- Stock task-management TASKS.md format (docs/design-recap.md §"task-management").
create function public.export_tasks_md(p_now timestamptz default now())
returns text
language plpgsql
stable
security invoker
set search_path = public, extensions
as $$
declare
  v_today date;
  v_tz text;
  v_out text := E'# Tasks\n';
begin
  perform private.assert_caller();
  v_today := private.local_today(p_now);
  v_tz := public.get_preferences() ->> 'timezone';

  v_out := v_out || E'\n## Active\n\n' || coalesce((
    select string_agg('- [ ] **' || t.title || '**'
      || coalesce(' - ' || nullif(concat_ws('; ',
           nullif(btrim(t.context), ''),
           (select 'for ' || p.full_name from people p where p.id = t.for_person_id),
           (select pr.name from projects pr where pr.id = t.project_id),
           case when t.due_date is not null then 'due ' || to_char(t.due_date, 'YYYY-MM-DD') end), ''), ''),
      E'\n' order by t.due_date nulls last, t.sort_order nulls last, t.created_at)
    from tasks t where t.status = 'active' and t.archived_at is null), '') || E'\n';

  v_out := v_out || E'\n## Waiting On\n\n' || coalesce((
    select string_agg('- [ ] **' || t.title || '**'
      || coalesce(' - ' || nullif(concat_ws('; ',
           nullif(btrim(t.context), ''),
           (select 'waiting on ' || p.full_name from people p where p.id = t.for_person_id),
           case when t.waiting_since is not null then 'since ' || to_char((t.waiting_since at time zone v_tz)::date, 'YYYY-MM-DD') end), ''), ''),
      E'\n' order by t.waiting_since nulls last)
    from tasks t where t.status = 'waiting' and t.archived_at is null), '') || E'\n';

  v_out := v_out || E'\n## Someday\n\n' || coalesce((
    select string_agg('- [ ] **' || t.title || '**' || coalesce(' - ' || nullif(btrim(t.context), ''), ''),
      E'\n' order by t.created_at)
    from tasks t where t.status = 'someday' and t.archived_at is null), '') || E'\n';

  -- Done = closed in the last 7 days on the local date
  v_out := v_out || E'\n## Done\n\n' || coalesce((
    select string_agg(
      case when t.status = 'done'
        then '- [x] ~~' || t.title || '~~ (' || to_char(d.closed_on, 'YYYY-MM-DD') || ')'
        else '- [x] ~~' || t.title || '~~ (' || to_char(d.closed_on, 'YYYY-MM-DD') || ', cancelled: ' || t.cancel_reason || ')'
      end, E'\n' order by d.closed_on desc)
    from tasks t
    cross join lateral (select (coalesce(t.completed_at, t.cancelled_at) at time zone v_tz)::date as closed_on) d
    where t.status in ('done', 'cancelled') and d.closed_on > v_today - 7), '') || E'\n';

  return v_out;
end;
$$;

-- Stock memory-management CLAUDE.md hot cache format (docs/design-recap.md §"memory-management").
create function public.export_hot_md(p_now timestamptz default now())
returns text
language plpgsql
stable
security invoker
set search_path = public, extensions
as $$
declare
  v jsonb;
  v_out text := E'# Memory\n';
begin
  perform private.assert_caller();
  v := public.hot_cache(p_now);
  v_out := v_out || E'\n## Me\n\n' || coalesce(v ->> 'me', '') || E'\n';
  v_out := v_out || E'\n## People\n\n| Who | Role |\n|-----|------|\n' || coalesce((
    select string_agg('| **' || (p -> 'nicknames' ->> 0) || '** | ' || (p ->> 'full_name')
                      || coalesce(', ' || nullif(p ->> 'role', ''), '') || ' |', E'\n')
    from jsonb_array_elements(v -> 'people') p), '') || E'\n';
  v_out := v_out || E'\n## Terms\n\n| Term | Meaning |\n|------|---------|\n' || coalesce((
    select string_agg('| ' || (g ->> 'term') || ' | ' || (g ->> 'meaning') || ' |', E'\n')
    from jsonb_array_elements(v -> 'glossary') g), '') || E'\n';
  v_out := v_out || E'\n## Projects\n\n| Name | What |\n|------|------|\n' || coalesce((
    select string_agg('| **' || (pr ->> 'name') || '** | ' || coalesce(pr ->> 'summary', '') || ' |', E'\n')
    from jsonb_array_elements(v -> 'projects') pr), '') || E'\n';
  v_out := v_out || E'\n## Preferences\n\n' || coalesce((
    select string_agg('- ' || (i #>> '{}'), E'\n') from jsonb_array_elements(v -> 'preferences' -> 'items') i), '') || E'\n';
  return v_out;
end;
$$;

-- ── dashboard list reads; page on updated_at with p_before ───────────────────

create function public.list_tasks(p_statuses task_status[] default null, p_project_id uuid default null,
                                  p_limit int default 50, p_before timestamptz default null)
returns jsonb
language plpgsql stable security invoker set search_path = public, extensions
as $$
begin
  perform private.assert_caller();
  return coalesce((
    select jsonb_agg(to_jsonb(t) - 'embedding' - 'fts' order by t.updated_at desc)
    from (select * from tasks
          where (p_statuses is null or status = any (p_statuses))
            and (p_project_id is null or project_id = p_project_id)
            and (p_before is null or updated_at < p_before)
            and (archived_at is null or status in ('done', 'cancelled'))
          order by updated_at desc limit least(greatest(p_limit, 1), 200)) t), '[]'::jsonb);
end;
$$;

create function public.list_notes(p_kind note_kind default null, p_stage idea_stage default null,
                                  p_include_archived boolean default false,
                                  p_limit int default 50, p_before timestamptz default null)
returns jsonb
language plpgsql stable security invoker set search_path = public, extensions
as $$
begin
  perform private.assert_caller();
  return coalesce((
    select jsonb_agg(to_jsonb(n) - 'embedding' - 'fts' order by n.updated_at desc)
    from (select * from notes
          where (p_kind is null or kind = p_kind)
            and (p_stage is null or stage = p_stage)
            and (p_include_archived or archived_at is null)
            and (p_before is null or updated_at < p_before)
          order by updated_at desc limit least(greatest(p_limit, 1), 200)) n), '[]'::jsonb);
end;
$$;

create function public.get_note(p_id uuid)
returns jsonb
language plpgsql stable security invoker set search_path = public, extensions
as $$
declare
  v jsonb;
begin
  perform private.assert_caller();
  select (to_jsonb(n) - 'embedding' - 'fts') || jsonb_build_object('links', coalesce((
           select jsonb_agg(jsonb_build_object('id', l.id, 'target_type', l.target_type, 'target_id', l.target_id,
                                               'created_at', l.created_at, 'updated_by', l.updated_by) order by l.created_at)
           from note_links l where l.note_id = n.id and l.removed_at is null), '[]'::jsonb))
  into v from notes n where n.id = p_id;
  if v is null then
    raise exception using message = 'NOTE_NOT_FOUND', errcode = 'P0001';
  end if;
  return v;
end;
$$;

create function public.list_people(p_limit int default 50, p_before timestamptz default null)
returns jsonb
language plpgsql stable security invoker set search_path = public, extensions
as $$
begin
  perform private.assert_caller();
  return coalesce((
    select jsonb_agg((to_jsonb(p) - 'embedding' - 'fts') || jsonb_build_object('open_agenda_count',
             (select count(*) from agenda_items a where a.person_id = p.id and a.discussed_at is null))
           order by p.updated_at desc)
    from (select * from people where archived_at is null and (p_before is null or updated_at < p_before)
          order by updated_at desc limit least(greatest(p_limit, 1), 200)) p), '[]'::jsonb);
end;
$$;

create function public.list_projects(p_include_closed boolean default false,
                                     p_limit int default 50, p_before timestamptz default null)
returns jsonb
language plpgsql stable security invoker set search_path = public, extensions
as $$
begin
  perform private.assert_caller();
  return coalesce((
    select jsonb_agg(to_jsonb(pr) - 'embedding' - 'fts' order by pr.updated_at desc)
    from (select * from projects
          where (p_include_closed or status not in ('completed', 'cancelled'))
            and (p_before is null or updated_at < p_before)
          order by updated_at desc limit least(greatest(p_limit, 1), 200)) pr), '[]'::jsonb);
end;
$$;

create function public.list_glossary(p_limit int default 50, p_before timestamptz default null)
returns jsonb
language plpgsql stable security invoker set search_path = public, extensions
as $$
begin
  perform private.assert_caller();
  return coalesce((
    select jsonb_agg(to_jsonb(g) order by g.updated_at desc)
    from (select * from glossary where p_before is null or updated_at < p_before
          order by updated_at desc limit least(greatest(p_limit, 1), 200)) g), '[]'::jsonb);
end;
$$;

create function public.list_reminders(p_include_fired boolean default false, p_include_dismissed boolean default false,
                                      p_limit int default 50, p_before timestamptz default null)
returns jsonb
language plpgsql stable security invoker set search_path = public, extensions
as $$
begin
  perform private.assert_caller();
  return coalesce((
    select jsonb_agg(to_jsonb(r) order by r.remind_at)
    from (select * from reminders
          where (p_include_fired or fired_at is null)
            and (p_include_dismissed or dismissed_at is null)
            and (p_before is null or updated_at < p_before)
          order by updated_at desc limit least(greatest(p_limit, 1), 200)) r), '[]'::jsonb);
end;
$$;

revoke execute on function public.hot_cache(timestamptz) from public, anon, authenticated, service_role;
revoke execute on function public.export_tasks_md(timestamptz) from public, anon, authenticated, service_role;
revoke execute on function public.export_hot_md(timestamptz) from public, anon, authenticated, service_role;
revoke execute on function public.list_tasks(task_status[], uuid, int, timestamptz) from public, anon, authenticated, service_role;
revoke execute on function public.list_notes(note_kind, idea_stage, boolean, int, timestamptz) from public, anon, authenticated, service_role;
revoke execute on function public.get_note(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.list_people(int, timestamptz) from public, anon, authenticated, service_role;
revoke execute on function public.list_projects(boolean, int, timestamptz) from public, anon, authenticated, service_role;
revoke execute on function public.list_glossary(int, timestamptz) from public, anon, authenticated, service_role;
revoke execute on function public.list_reminders(boolean, boolean, int, timestamptz) from public, anon, authenticated, service_role;
grant execute on function public.hot_cache(timestamptz) to authenticated;
grant execute on function public.export_tasks_md(timestamptz) to authenticated;
grant execute on function public.export_hot_md(timestamptz) to authenticated;
grant execute on function public.list_tasks(task_status[], uuid, int, timestamptz) to authenticated;
grant execute on function public.list_notes(note_kind, idea_stage, boolean, int, timestamptz) to authenticated;
grant execute on function public.get_note(uuid) to authenticated;
grant execute on function public.list_people(int, timestamptz) to authenticated;
grant execute on function public.list_projects(boolean, int, timestamptz) to authenticated;
grant execute on function public.list_glossary(int, timestamptz) to authenticated;
grant execute on function public.list_reminders(boolean, boolean, int, timestamptz) to authenticated;
