-- 0014 — agenda (SPEC §4.6)

create function public.add_agenda_item(p_person_id uuid, p_body text, p_source_note_id uuid default null,
                                       p_source_task_id uuid default null, p_actor text default 'user')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v agenda_items;
begin
  perform private.assert_caller(p_actor);
  if p_person_id is null then
    perform private.raise_contract('PERSON_REQUIRED');
  end if;
  perform private.assert_owned('person', p_person_id, 'PERSON_NOT_FOUND');
  perform private.assert_owned('note', p_source_note_id);
  perform private.assert_owned('task', p_source_task_id);
  if coalesce(btrim(p_body), '') = '' then
    perform private.raise_contract('AGENDA_BODY_REQUIRED');
  end if;
  insert into agenda_items (person_id, body, source_note_id, source_task_id, updated_by)
  values (p_person_id, p_body, p_source_note_id, p_source_task_id, p_actor)
  returning * into v;
  return to_jsonb(v);
end;
$$;

-- Read-only: the meeting prep brief in one call.
create function public.agenda_for(p_person_id uuid)
returns jsonb
language plpgsql
stable
security invoker
set search_path = public, extensions
as $$
begin
  perform private.assert_caller();
  if not exists (select 1 from people where id = p_person_id) then
    raise exception using message = 'PERSON_NOT_FOUND', errcode = 'P0001';
  end if;
  return jsonb_build_object(
    'person', (select to_jsonb(p) - 'embedding' - 'fts' from people p where p.id = p_person_id),
    'open_items', coalesce((
      select jsonb_agg(to_jsonb(a) || jsonb_build_object('flagged', a.deferred_count >= 3)
                       order by a.created_at, a.sort_order nulls last)
      from agenda_items a where a.person_id = p_person_id and a.discussed_at is null), '[]'::jsonb),
    'open_tasks', coalesce((
      select jsonb_agg(to_jsonb(t) - 'embedding' - 'fts' order by t.due_date nulls last, t.created_at)
      from tasks t where t.for_person_id = p_person_id and t.status = 'active' and t.archived_at is null), '[]'::jsonb),
    'waiting_tasks', coalesce((
      select jsonb_agg(to_jsonb(t) - 'embedding' - 'fts' order by t.waiting_since nulls last)
      from tasks t where t.for_person_id = p_person_id and t.status = 'waiting' and t.archived_at is null), '[]'::jsonb),
    'last_meeting_note', (
      select to_jsonb(n) - 'embedding' - 'fts'
      from notes n join note_links l on l.note_id = n.id
      where n.kind = 'meeting' and n.archived_at is null
        and l.target_type = 'person' and l.target_id = p_person_id and l.removed_at is null
      order by n.captured_at desc limit 1)
  );
end;
$$;

create function public.close_agenda_items(p_person_id uuid, p_discussed uuid[], p_outcomes text[],
                                          p_deferred uuid[] default '{}', p_actor text default 'user')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
  v_disc int;
  v_def int;
begin
  perform private.assert_caller(p_actor);
  perform private.assert_owned('person', p_person_id, 'PERSON_NOT_FOUND');
  if coalesce(cardinality(p_discussed), 0) <> coalesce(cardinality(p_outcomes), 0) then
    perform private.raise_contract('ARRAY_LENGTH_MISMATCH');
  end if;
  if exists (
    select 1 from unnest(coalesce(p_discussed, '{}') || coalesce(p_deferred, '{}')) i
    where not exists (select 1 from agenda_items a where a.id = i and a.owner_id = v_uid
                      and a.person_id = p_person_id and a.discussed_at is null)
  ) then
    perform private.raise_contract('AGENDA_ITEM_NOT_FOUND');
  end if;

  update agenda_items a set discussed_at = now(), outcome = d.outcome, updated_by = p_actor
  from unnest(coalesce(p_discussed, '{}'), coalesce(p_outcomes, '{}')) as d(id, outcome)
  where a.id = d.id;
  get diagnostics v_disc = row_count;

  update agenda_items set deferred_count = deferred_count + 1, updated_by = p_actor
  where id = any (coalesce(p_deferred, '{}')) and not (id = any (coalesce(p_discussed, '{}')));
  get diagnostics v_def = row_count;

  return jsonb_build_object('discussed', v_disc, 'deferred', v_def);
end;
$$;

create function public.drop_agenda_item(p_id uuid, p_reason text, p_actor text default 'user')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v agenda_items;
begin
  perform private.assert_caller(p_actor);
  if coalesce(btrim(p_reason), '') = '' then
    perform private.raise_contract('DROP_REASON_REQUIRED');
  end if;
  update agenda_items set discussed_at = now(), outcome = 'dropped: ' || p_reason, updated_by = p_actor
  where id = p_id and owner_id = auth.uid() and discussed_at is null
  returning * into v;
  if not found then
    perform private.raise_contract('AGENDA_ITEM_NOT_FOUND');
  end if;
  return to_jsonb(v);
end;
$$;

-- Read-only: deferred three or more times, or open for more than 60 days.
create function public.stale_agenda_items(p_now timestamptz default now())
returns jsonb
language plpgsql
stable
security invoker
set search_path = public, extensions
as $$
begin
  perform private.assert_caller();
  return coalesce((
    select jsonb_agg(to_jsonb(a) || jsonb_build_object('person_name', p.full_name) order by a.created_at)
    from agenda_items a join people p on p.id = a.person_id
    where a.discussed_at is null
      and (a.deferred_count >= 3 or a.created_at < p_now - interval '60 days')
  ), '[]'::jsonb);
end;
$$;

revoke execute on function public.add_agenda_item(uuid, text, uuid, uuid, text) from public, anon, authenticated, service_role;
revoke execute on function public.agenda_for(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.close_agenda_items(uuid, uuid[], text[], uuid[], text) from public, anon, authenticated, service_role;
revoke execute on function public.drop_agenda_item(uuid, text, text) from public, anon, authenticated, service_role;
revoke execute on function public.stale_agenda_items(timestamptz) from public, anon, authenticated, service_role;
grant execute on function public.add_agenda_item(uuid, text, uuid, uuid, text) to authenticated;
grant execute on function public.agenda_for(uuid) to authenticated;
grant execute on function public.close_agenda_items(uuid, uuid[], text[], uuid[], text) to authenticated;
grant execute on function public.drop_agenda_item(uuid, text, text) to authenticated;
grant execute on function public.stale_agenda_items(timestamptz) to authenticated;
