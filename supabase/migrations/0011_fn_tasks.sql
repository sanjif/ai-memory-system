-- 0011 — tasks and the clobber guard (SPEC §4.3)

-- Load pgvector in this session first. On the hosted project the migration role is not a superuser,
-- and `set hnsw.iterative_scan` on a function is refused while the parameter is still an unloaded
-- placeholder (42501). Casting a vector loads the library and registers the real, user-settable GUC.
select '[1]'::extensions.vector(1);

-- P0-8: raise RECENT_EDIT_CONFLICT when another actor changed the row within the window.
create function private.assert_not_recently_edited(p_table text, p_id uuid, p_actor text)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_at  timestamptz;
  v_by  text;
  v_win int := coalesce((private.app_setting('clobber_window_minutes') #>> '{}')::int, 5);
begin
  case p_table
    when 'tasks' then
      select updated_at, updated_by into v_at, v_by from public.tasks where id = p_id and owner_id = auth.uid();
    when 'notes' then
      select updated_at, updated_by into v_at, v_by from public.notes where id = p_id and owner_id = auth.uid();
    else
      raise exception using message = 'UNKNOWN_GUARDED_TABLE', errcode = 'P0001', detail = coalesce(p_table, 'null');
  end case;
  if v_at is not null and v_by <> p_actor and v_at > now() - make_interval(mins => v_win) then
    raise exception using message = 'RECENT_EDIT_CONFLICT', errcode = 'P0001',
      detail = jsonb_build_object('updated_by', v_by, 'updated_at', v_at)::text;
  end if;
end;
$$;
revoke execute on function private.assert_not_recently_edited(text, uuid, text) from public, anon, authenticated, service_role;

create function private.task_json(t public.tasks)
returns jsonb
language sql
immutable
set search_path = ''
as $$ select to_jsonb(t) - 'embedding' - 'fts' $$;
revoke execute on function private.task_json(public.tasks) from public, anon, authenticated, service_role;

-- Fetches the caller's task or raises TASK_NOT_FOUND.
create function private.get_task(p_id uuid)
returns public.tasks
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v public.tasks;
begin
  select * into v from public.tasks where id = p_id and owner_id = auth.uid();
  if not found then
    raise exception using message = 'TASK_NOT_FOUND', errcode = 'P0001', detail = jsonb_build_object('id', p_id)::text;
  end if;
  return v;
end;
$$;
revoke execute on function private.get_task(uuid) from public, anon, authenticated, service_role;

create function public.complete_task(p_id uuid, p_actor text default 'user', p_force boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v tasks;
begin
  perform private.assert_caller(p_actor);
  v := private.get_task(p_id);
  if v.status = 'done' then
    return private.task_json(v);
  end if;
  if not p_force then
    perform private.assert_not_recently_edited('tasks', p_id, p_actor);
  end if;
  update tasks set status = 'done', completed_at = now(), waiting_since = null,
                   cancelled_at = null, cancel_reason = null, updated_by = p_actor
  where id = p_id and owner_id = auth.uid()
  returning * into v;
  return private.task_json(v);
end;
$$;

create function public.cancel_task(p_id uuid, p_reason text, p_actor text default 'user')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v tasks;
begin
  perform private.assert_caller(p_actor);
  if coalesce(btrim(p_reason), '') = '' then
    perform private.raise_contract('CANCEL_REASON_REQUIRED');
  end if;
  v := private.get_task(p_id);
  update tasks set status = 'cancelled', cancelled_at = now(), cancel_reason = p_reason,
                   waiting_since = null, completed_at = null, updated_by = p_actor
  where id = p_id and owner_id = auth.uid()
  returning * into v;
  return private.task_json(v);
end;
$$;

create function public.set_task_status(p_id uuid, p_status task_status, p_actor text default 'user')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v tasks;
begin
  perform private.assert_caller(p_actor);
  if p_status in ('done', 'cancelled') then
    perform private.raise_contract('USE_DEDICATED_FUNCTION',
      jsonb_build_object('status', p_status, 'use', case p_status when 'done' then 'complete_task' else 'cancel_task' end));
  end if;
  v := private.get_task(p_id);
  if v.status = p_status then
    return private.task_json(v);
  end if;
  update tasks set
    status        = p_status,
    waiting_since = case when p_status = 'waiting' then now() else null end,
    completed_at  = null,
    cancelled_at  = null,
    cancel_reason = null,
    archived_at   = null,          -- reopening a closed task brings it back from the archive
    updated_by    = p_actor
  where id = p_id and owner_id = auth.uid()
  returning * into v;
  return private.task_json(v);
end;
$$;

create function public.update_task(p_id uuid, p_patch jsonb, p_actor text default 'user', p_force boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v tasks;
begin
  perform private.assert_caller(p_actor);
  perform private.assert_patch_keys(p_patch, array['title','context','due_date','for_person_id','project_id','sort_order']);
  if p_patch ? 'title' and coalesce(btrim(p_patch ->> 'title'), '') = '' then
    perform private.raise_contract('TASK_TITLE_REQUIRED');
  end if;
  v := private.get_task(p_id);
  if not p_force then
    perform private.assert_not_recently_edited('tasks', p_id, p_actor);
  end if;
  perform private.assert_owned('person',  (p_patch ->> 'for_person_id')::uuid);
  perform private.assert_owned('project', (p_patch ->> 'project_id')::uuid);

  update tasks set
    title         = case when p_patch ? 'title'         then p_patch ->> 'title' else title end,
    context       = case when p_patch ? 'context'       then p_patch ->> 'context' else context end,
    due_date      = case when p_patch ? 'due_date'      then (p_patch ->> 'due_date')::date else due_date end,
    for_person_id = case when p_patch ? 'for_person_id' then (p_patch ->> 'for_person_id')::uuid else for_person_id end,
    project_id    = case when p_patch ? 'project_id'    then (p_patch ->> 'project_id')::uuid else project_id end,
    sort_order    = case when p_patch ? 'sort_order'    then (p_patch ->> 'sort_order')::int else sort_order end,
    updated_by    = p_actor
  where id = p_id and owner_id = auth.uid()
  returning * into v;
  return private.task_json(v);
end;
$$;

-- Read-only: overdue → due this week → waiting → rest, on the owner's local date.
create function public.my_plate(p_now timestamptz default now())
returns jsonb
language plpgsql
stable
security invoker
set search_path = public, extensions
as $$
declare
  v_today date;
begin
  perform private.assert_caller();
  v_today := private.local_today(p_now);
  return (
    with open_tasks as (
      select t.*,
        case
          when t.due_date < v_today then 1
          when t.due_date between v_today and v_today + 6 then 2
          when t.status = 'waiting' then 3
          else 4
        end as grp
      from tasks t
      where t.status in ('active', 'waiting') and t.archived_at is null
    )
    select jsonb_agg(jsonb_build_object('group', g.name, 'tasks', coalesce((
      select jsonb_agg(to_jsonb(o) - 'embedding' - 'fts' - 'grp'
                       order by o.due_date nulls last, o.sort_order nulls last, o.created_at)
      from open_tasks o where o.grp = g.n), '[]'::jsonb)) order by g.n)
    from (values (1, 'overdue'), (2, 'due_this_week'), (3, 'waiting'), (4, 'rest')) g(n, name)
  );
end;
$$;

-- Read-only: active tasks with no content edit in p_days, no context, or overdue on the local date.
create function public.stale_tasks(p_days int default 30, p_now timestamptz default now())
returns setof public.tasks
language plpgsql
stable
security invoker
set search_path = public, extensions
as $$
declare
  v_today date;
begin
  perform private.assert_caller();
  v_today := private.local_today(p_now);
  return query
    select t.* from tasks t
    where t.status = 'active' and t.archived_at is null
      and (t.updated_at < p_now - make_interval(days => p_days)
           or coalesce(btrim(t.context), '') = ''
           or t.due_date < v_today)
    order by t.due_date nulls last, t.updated_at;
end;
$$;

-- Read-only: match incoming tracker tasks by external id, then cosine, then trigram.
-- p_incoming: [{ external_id, title, url?, embedding?: number[512] }]
create function public.diff_external_tasks(p_source text, p_incoming jsonb)
returns jsonb
language plpgsql
stable
security invoker
set search_path = public, extensions
set hnsw.iterative_scan = strict_order
as $$
declare
  v_threshold float := coalesce((private.app_setting('dedup_threshold') #>> '{}')::float, 0.85);
  v_item      jsonb;
  v_task_id   uuid;
  v_score     float;
  v_vec       halfvec(512);
  v_new       jsonb := '[]';
  v_matched   jsonb := '[]';
  v_seen      uuid[] := '{}';
begin
  perform private.assert_caller();
  if jsonb_typeof(p_incoming) <> 'array' then
    raise exception using message = 'INVALID_PAYLOAD', errcode = 'P0001';
  end if;

  for v_item in select * from jsonb_array_elements(p_incoming) loop
    v_task_id := null;

    -- 1. external id
    select t.id into v_task_id from tasks t
    where t.external_source = p_source and t.external_id = v_item ->> 'external_id' limit 1;
    if v_task_id is not null then
      v_matched := v_matched || jsonb_build_object('incoming', v_item - 'embedding', 'task_id', v_task_id, 'score', 1, 'method', 'id');
      v_seen := v_seen || v_task_id;
      continue;
    end if;

    -- 2. cosine on the incoming title's embedding
    if jsonb_typeof(v_item -> 'embedding') = 'array' then
      v_vec := ((v_item ->> 'embedding')::vector(512))::halfvec(512);
      select t.id, 1 - (t.embedding <=> v_vec) into v_task_id, v_score
      from tasks t
      where t.archived_at is null and t.embedding is not null and t.id <> all (v_seen)
      order by t.embedding <=> v_vec
      limit 1;
      if v_task_id is not null and v_score >= v_threshold then
        v_matched := v_matched || jsonb_build_object('incoming', v_item - 'embedding', 'task_id', v_task_id, 'score', round(v_score::numeric, 4), 'method', 'vector');
        v_seen := v_seen || v_task_id;
        continue;
      end if;
      v_task_id := null;
    end if;

    -- 3. trigram on the title
    select t.id, similarity(t.title, v_item ->> 'title') into v_task_id, v_score
    from tasks t
    where t.archived_at is null and t.id <> all (v_seen) and similarity(t.title, v_item ->> 'title') >= 0.5
    order by similarity(t.title, v_item ->> 'title') desc
    limit 1;
    if v_task_id is not null then
      v_matched := v_matched || jsonb_build_object('incoming', v_item - 'embedding', 'task_id', v_task_id, 'score', round(v_score::numeric, 4), 'method', 'trigram');
      v_seen := v_seen || v_task_id;
      continue;
    end if;

    v_new := v_new || jsonb_build_array(v_item - 'embedding');
  end loop;

  return jsonb_build_object(
    'new', v_new,
    'matched', v_matched,
    'missing', coalesce((
      select jsonb_agg(t.id) from tasks t
      where t.external_source = p_source and t.archived_at is null
        and t.status not in ('done', 'cancelled')
        and t.external_id not in (select e ->> 'external_id' from jsonb_array_elements(p_incoming) e where e ->> 'external_id' is not null)
    ), '[]'::jsonb));
end;
$$;

revoke execute on function public.complete_task(uuid, text, boolean)          from public, anon, authenticated, service_role;
revoke execute on function public.cancel_task(uuid, text, text)               from public, anon, authenticated, service_role;
revoke execute on function public.set_task_status(uuid, task_status, text)    from public, anon, authenticated, service_role;
revoke execute on function public.update_task(uuid, jsonb, text, boolean)     from public, anon, authenticated, service_role;
revoke execute on function public.my_plate(timestamptz)                       from public, anon, authenticated, service_role;
revoke execute on function public.stale_tasks(int, timestamptz)               from public, anon, authenticated, service_role;
revoke execute on function public.diff_external_tasks(text, jsonb)            from public, anon, authenticated, service_role;
grant execute on function public.complete_task(uuid, text, boolean)           to authenticated;
grant execute on function public.cancel_task(uuid, text, text)                to authenticated;
grant execute on function public.set_task_status(uuid, task_status, text)     to authenticated;
grant execute on function public.update_task(uuid, jsonb, text, boolean)      to authenticated;
grant execute on function public.my_plate(timestamptz)                        to authenticated;
grant execute on function public.stale_tasks(int, timestamptz)                to authenticated;
grant execute on function public.diff_external_tasks(text, jsonb)             to authenticated;
