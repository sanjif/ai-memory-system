-- 0012 — people, projects, glossary (SPEC §4.4)

create function public.upsert_person(p jsonb, p_actor text default 'user')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
  v people;
  v_id uuid;
  v_nicks text[];
begin
  perform private.assert_caller(p_actor);
  perform private.assert_patch_keys(p, array['id','full_name','nicknames','role','team','reports_to','communication_prefs','body']);
  if p ? 'nicknames' and jsonb_typeof(p -> 'nicknames') <> 'array' then
    perform private.raise_contract('NICKNAMES_REQUIRED');
  end if;
  v_nicks := private.merge_arrays('{}', array(select btrim(x) from jsonb_array_elements_text(coalesce(p -> 'nicknames', '[]')) x));
  perform private.assert_owned('person', (p ->> 'reports_to')::uuid);

  if p ? 'id' then
    v_id := (p ->> 'id')::uuid;
    perform private.assert_owned('person', v_id, 'PERSON_NOT_FOUND');
  elsif p ->> 'full_name' is not null then
    select id into v_id from people
    where owner_id = v_uid and archived_at is null and lower(full_name) = lower(btrim(p ->> 'full_name'))
    limit 1;
  end if;

  if v_id is null then
    if coalesce(btrim(p ->> 'full_name'), '') = '' then
      perform private.raise_contract('FULL_NAME_REQUIRED');
    end if;
    if cardinality(v_nicks) = 0 then
      perform private.raise_contract('NICKNAMES_REQUIRED');
    end if;
    insert into people (full_name, nicknames, role, team, reports_to, communication_prefs, body, updated_by)
    values (btrim(p ->> 'full_name'), v_nicks, p ->> 'role', p ->> 'team', (p ->> 'reports_to')::uuid,
            p ->> 'communication_prefs', p ->> 'body', p_actor)
    returning * into v;
  else
    if p ? 'full_name' and coalesce(btrim(p ->> 'full_name'), '') = '' then
      perform private.raise_contract('FULL_NAME_REQUIRED');
    end if;
    update people set
      full_name = case when p ? 'full_name' then btrim(p ->> 'full_name') else full_name end,
      nicknames = private.merge_arrays(nicknames, v_nicks),
      role = case when p ? 'role' then p ->> 'role' else role end,
      team = case when p ? 'team' then p ->> 'team' else team end,
      reports_to = case when p ? 'reports_to' then (p ->> 'reports_to')::uuid else reports_to end,
      communication_prefs = case when p ? 'communication_prefs' then p ->> 'communication_prefs' else communication_prefs end,
      body = case when p ? 'body' then p ->> 'body' else body end,
      updated_by = p_actor
    where id = v_id and owner_id = v_uid
    returning * into v;
  end if;
  return to_jsonb(v) - 'embedding' - 'fts';
end;
$$;

create function public.merge_people(p_keep uuid, p_drop uuid, p_actor text default 'user')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
  v_drop people;
  v people;
begin
  perform private.assert_caller(p_actor);
  if p_keep = p_drop then
    perform private.raise_contract('MERGE_SAME_PERSON');
  end if;
  perform private.assert_owned('person', p_keep, 'PERSON_NOT_FOUND');
  perform private.assert_owned('person', p_drop, 'PERSON_NOT_FOUND');
  select * into v_drop from people where id = p_drop;

  update tasks        set for_person_id = p_keep, updated_by = p_actor where owner_id = v_uid and for_person_id = p_drop;
  update agenda_items set person_id = p_keep, updated_by = p_actor where owner_id = v_uid and person_id = p_drop;
  update glossary     set ref_person_id = p_keep, updated_by = p_actor where owner_id = v_uid and ref_person_id = p_drop;
  update people       set reports_to = p_keep, updated_by = p_actor where owner_id = v_uid and reports_to = p_drop and id <> p_keep;

  -- Links: a note already linked to the kept person keeps that link, and the duplicate is marked removed.
  update note_links l set removed_at = now(), updated_by = p_actor
  where l.owner_id = v_uid and l.target_type = 'person' and l.target_id = p_drop and l.removed_at is null
    and exists (select 1 from note_links k where k.note_id = l.note_id and k.target_type = 'person'
                and k.target_id = p_keep and k.removed_at is null);
  update note_links set target_id = p_keep, updated_by = p_actor
  where owner_id = v_uid and target_type = 'person' and target_id = p_drop and removed_at is null;

  update people set
    nicknames = private.merge_arrays(nicknames, v_drop.nicknames || v_drop.full_name),
    role = coalesce(role, v_drop.role),
    team = coalesce(team, v_drop.team),
    communication_prefs = coalesce(communication_prefs, v_drop.communication_prefs),
    body = case when v_drop.body is null then body
                when body is null then v_drop.body
                else body || E'\n\n' || v_drop.body end,
    updated_by = p_actor
  where id = p_keep
  returning * into v;

  -- never deleted (ground rule 5)
  update people set archived_at = now() where id = p_drop;

  return to_jsonb(v) - 'embedding' - 'fts';
end;
$$;

create function public.upsert_project(p jsonb, p_actor text default 'user')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
  v projects;
  v_id uuid;
  v_aliases text[];
begin
  perform private.assert_caller(p_actor);
  perform private.assert_patch_keys(p, array['id','name','aliases','status','summary','body']);
  if p ? 'status' and p ->> 'status' not in ('active', 'paused') then
    perform private.raise_contract('USE_CLOSE_PROJECT', jsonb_build_object('status', p ->> 'status'));
  end if;
  v_aliases := private.merge_arrays('{}', array(select btrim(x) from jsonb_array_elements_text(coalesce(p -> 'aliases', '[]')) x));

  if p ? 'id' then
    v_id := (p ->> 'id')::uuid;
    perform private.assert_owned('project', v_id, 'PROJECT_NOT_FOUND');
  elsif p ->> 'name' is not null then
    select id into v_id from projects where owner_id = v_uid and lower(name) = lower(btrim(p ->> 'name'));
  end if;

  if v_id is null then
    if coalesce(btrim(p ->> 'name'), '') = '' then
      perform private.raise_contract('PROJECT_NAME_REQUIRED');
    end if;
    insert into projects (name, aliases, status, summary, body, updated_by)
    values (btrim(p ->> 'name'), v_aliases, coalesce(p ->> 'status', 'active')::project_status,
            p ->> 'summary', p ->> 'body', p_actor)
    returning * into v;
  else
    if p ? 'name' and coalesce(btrim(p ->> 'name'), '') = '' then
      perform private.raise_contract('PROJECT_NAME_REQUIRED');
    end if;
    update projects set
      name    = case when p ? 'name' then btrim(p ->> 'name') else name end,
      aliases = private.merge_arrays(aliases, v_aliases),
      status  = case when p ? 'status' then (p ->> 'status')::project_status else status end,
      closed_at    = case when p ? 'status' then null else closed_at end,
      close_reason = case when p ? 'status' then null else close_reason end,
      summary = case when p ? 'summary' then p ->> 'summary' else summary end,
      body    = case when p ? 'body' then p ->> 'body' else body end,
      updated_by = p_actor
    where id = v_id and owner_id = v_uid
    returning * into v;
  end if;
  return to_jsonb(v) - 'embedding' - 'fts';
end;
$$;

create function public.close_project(p_id uuid, p_status project_status, p_reason text,
                                     p_open_task_policy text, p_actor text default 'user')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
  v projects;
  v_n int;
begin
  perform private.assert_caller(p_actor);
  if p_status not in ('completed', 'cancelled') then
    perform private.raise_contract('INVALID_PROJECT_STATUS', jsonb_build_object('status', p_status));
  end if;
  if coalesce(btrim(p_reason), '') = '' then
    perform private.raise_contract('CLOSE_REASON_REQUIRED');
  end if;
  if p_open_task_policy is null or p_open_task_policy not in ('cancel', 'someday') then
    perform private.raise_contract('INVALID_OPEN_TASK_POLICY', jsonb_build_object('policy', p_open_task_policy));
  end if;
  perform private.assert_owned('project', p_id, 'PROJECT_NOT_FOUND');

  if p_open_task_policy = 'cancel' then
    update tasks set status = 'cancelled', cancelled_at = now(), cancel_reason = 'project closed: ' || p_reason,
                     waiting_since = null, updated_by = p_actor
    where owner_id = v_uid and project_id = p_id and status in ('active', 'waiting', 'someday');
  else
    update tasks set status = 'someday', waiting_since = null, updated_by = p_actor
    where owner_id = v_uid and project_id = p_id and status in ('active', 'waiting');
  end if;
  get diagnostics v_n = row_count;

  update projects set status = p_status, closed_at = now(), close_reason = p_reason, updated_by = p_actor
  where id = p_id and owner_id = v_uid
  returning * into v;
  return (to_jsonb(v) - 'embedding' - 'fts') || jsonb_build_object('open_tasks_changed', v_n);
end;
$$;

create function public.upsert_glossary(p jsonb, p_actor text default 'user')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
  v glossary;
  v_id uuid;
begin
  perform private.assert_caller(p_actor);
  perform private.assert_patch_keys(p, array['id','term','kind','meaning','context','ref_person_id','ref_project_id']);
  perform private.assert_owned('person',  (p ->> 'ref_person_id')::uuid);
  perform private.assert_owned('project', (p ->> 'ref_project_id')::uuid);
  if p ? 'meaning' and coalesce(btrim(p ->> 'meaning'), '') = '' then
    perform private.raise_contract('MEANING_REQUIRED');
  end if;

  if p ? 'id' then
    select id into v_id from glossary where id = (p ->> 'id')::uuid and owner_id = v_uid;
    if v_id is null then
      perform private.raise_contract('GLOSSARY_TERM_NOT_FOUND');
    end if;
  elsif p ->> 'term' is not null then
    select id into v_id from glossary where owner_id = v_uid and lower(term) = lower(btrim(p ->> 'term'));
  end if;

  if v_id is null then
    if coalesce(btrim(p ->> 'term'), '') = '' then
      perform private.raise_contract('TERM_REQUIRED');
    end if;
    if p ->> 'meaning' is null then
      perform private.raise_contract('MEANING_REQUIRED');
    end if;
    insert into glossary (term, kind, meaning, context, ref_person_id, ref_project_id, updated_by)
    values (btrim(p ->> 'term'), coalesce(p ->> 'kind', 'internal_term')::glossary_kind, p ->> 'meaning',
            p ->> 'context', (p ->> 'ref_person_id')::uuid, (p ->> 'ref_project_id')::uuid, p_actor)
    returning * into v;
  else
    update glossary set
      term    = case when p ? 'term' then btrim(p ->> 'term') else term end,
      kind    = case when p ? 'kind' then (p ->> 'kind')::glossary_kind else kind end,
      meaning = case when p ? 'meaning' then p ->> 'meaning' else meaning end,
      context = case when p ? 'context' then p ->> 'context' else context end,
      ref_person_id  = case when p ? 'ref_person_id'  then (p ->> 'ref_person_id')::uuid  else ref_person_id end,
      ref_project_id = case when p ? 'ref_project_id' then (p ->> 'ref_project_id')::uuid else ref_project_id end,
      updated_by = p_actor
    where id = v_id
    returning * into v;
  end if;
  return to_jsonb(v);
end;
$$;

revoke execute on function public.upsert_person(jsonb, text) from public, anon, authenticated, service_role;
revoke execute on function public.merge_people(uuid, uuid, text) from public, anon, authenticated, service_role;
revoke execute on function public.upsert_project(jsonb, text) from public, anon, authenticated, service_role;
revoke execute on function public.close_project(uuid, project_status, text, text, text) from public, anon, authenticated, service_role;
revoke execute on function public.upsert_glossary(jsonb, text) from public, anon, authenticated, service_role;
grant execute on function public.upsert_person(jsonb, text) to authenticated;
grant execute on function public.merge_people(uuid, uuid, text) to authenticated;
grant execute on function public.upsert_project(jsonb, text) to authenticated;
grant execute on function public.close_project(uuid, project_status, text, text, text) to authenticated;
grant execute on function public.upsert_glossary(jsonb, text) to authenticated;
