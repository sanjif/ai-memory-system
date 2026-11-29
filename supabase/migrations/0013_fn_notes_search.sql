-- 0013 — notes, ideas, links and search (SPEC §4.5)

-- Load pgvector in this session first. On the hosted project the migration role is not a superuser,
-- and `set hnsw.iterative_scan` on a function is refused while the parameter is still an unloaded
-- placeholder (42501). Casting a vector loads the library and registers the real, user-settable GUC.
select '[1]'::extensions.vector(1);

create function private.get_note(p_id uuid)
returns public.notes
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v public.notes;
begin
  select * into v from public.notes where id = p_id and owner_id = auth.uid();
  if not found then
    raise exception using message = 'NOTE_NOT_FOUND', errcode = 'P0001', detail = jsonb_build_object('id', p_id)::text;
  end if;
  return v;
end;
$$;
revoke execute on function private.get_note(uuid) from public, anon, authenticated, service_role;

create function public.set_idea_stage(p_note_id uuid, p_stage idea_stage, p_reason text default null,
                                      p_actor text default 'user')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
  v notes;
  v_project_id uuid;
  v_name text;
  v_allowed idea_stage[];
begin
  perform private.assert_caller(p_actor);
  v := private.get_note(p_note_id);
  if v.kind <> 'idea' then
    perform private.raise_contract('NOT_AN_IDEA');
  end if;
  if v.archived_at is not null then
    perform private.raise_contract('NOTE_ARCHIVED');
  end if;

  v_allowed := case v.stage
    when 'seed'      then array['exploring','parked','promoted','dropped']::idea_stage[]
    when 'exploring' then array['parked','promoted','dropped']::idea_stage[]
    when 'parked'    then array['exploring','promoted','dropped']::idea_stage[]
    else array[]::idea_stage[]   -- promoted and dropped are final
  end;
  if p_stage is null or not (p_stage = any (v_allowed)) then
    perform private.raise_contract('INVALID_STAGE_TRANSITION', jsonb_build_object('from', v.stage, 'to', p_stage));
  end if;
  if p_stage = 'dropped' and coalesce(btrim(p_reason), '') = '' then
    perform private.raise_contract('DROP_REASON_REQUIRED');
  end if;

  if p_stage = 'parked' then
    insert into reminders (remind_at, message, note_id, updated_by)
    values (now() + interval '14 days', 'Revisit idea: ' || coalesce(v.title, left(v.body, 80)), v.id, p_actor);
  elsif p_stage = 'promoted' then
    v_name := btrim(coalesce(nullif(btrim(v.title), ''), left(v.body, 80)));
    select id into v_project_id from projects where owner_id = v_uid and lower(name) = lower(v_name);
    if v_project_id is null then
      insert into projects (name, summary, updated_by)
      values (v_name, left(v.body, 500), p_actor)
      returning id into v_project_id;
    end if;
    -- re-link the idea and the notes around it to the new project
    update notes n set project_id = v_project_id, updated_by = p_actor
    where n.owner_id = v_uid and n.project_id is null and n.id <> v.id
      and (n.id in (select l.target_id from note_links l where l.note_id = v.id and l.target_type = 'note' and l.removed_at is null)
           or n.id in (select l.note_id from note_links l where l.target_type = 'note' and l.target_id = v.id and l.removed_at is null));
    insert into note_links (note_id, target_type, target_id, updated_by)
    values (v.id, 'project', v_project_id, p_actor) on conflict do nothing;
  end if;

  update notes set
    stage = p_stage,
    drop_reason = case when p_stage = 'dropped' then p_reason else drop_reason end,
    project_id = coalesce(v_project_id, project_id),
    updated_by = p_actor
  where id = v.id
  returning * into v;

  return (to_jsonb(v) - 'embedding' - 'fts') || jsonb_build_object('promoted_project_id', v_project_id);
end;
$$;

create function public.update_note(p_id uuid, p_patch jsonb, p_actor text default 'user', p_force boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v notes;
  v_kind note_kind;
begin
  perform private.assert_caller(p_actor);
  perform private.assert_patch_keys(p_patch, array['title','body','project_id','kind']);
  v := private.get_note(p_id);
  if v.archived_at is not null then
    perform private.raise_contract('NOTE_ARCHIVED');
  end if;
  if p_patch ? 'body' and coalesce(btrim(p_patch ->> 'body'), '') = '' then
    perform private.raise_contract('NOTE_BODY_REQUIRED');
  end if;
  if p_patch ? 'kind' then
    v_kind := (p_patch ->> 'kind')::note_kind;
    if (v_kind = 'idea') <> (v.kind = 'idea') then
      perform private.raise_contract('INVALID_KIND_CHANGE', jsonb_build_object('from', v.kind, 'to', v_kind));
    end if;
  end if;
  if not p_force then
    perform private.assert_not_recently_edited('notes', p_id, p_actor);
  end if;
  perform private.assert_owned('project', (p_patch ->> 'project_id')::uuid);

  update notes set
    title      = case when p_patch ? 'title' then p_patch ->> 'title' else title end,
    body       = case when p_patch ? 'body' then p_patch ->> 'body' else body end,
    project_id = case when p_patch ? 'project_id' then (p_patch ->> 'project_id')::uuid else project_id end,
    kind       = coalesce(v_kind, kind),
    updated_by = p_actor
  where id = p_id
  returning * into v;
  return to_jsonb(v) - 'embedding' - 'fts';
end;
$$;

create function public.archive_note(p_id uuid, p_actor text default 'user')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v notes;
begin
  perform private.assert_caller(p_actor);
  v := private.get_note(p_id);
  update notes set archived_at = coalesce(archived_at, now()) where id = p_id returning * into v;
  return to_jsonb(v) - 'embedding' - 'fts';
end;
$$;

create function public.restore_note(p_id uuid, p_actor text default 'user')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v notes;
begin
  perform private.assert_caller(p_actor);
  v := private.get_note(p_id);
  update notes set archived_at = null where id = p_id returning * into v;
  return to_jsonb(v) - 'embedding' - 'fts';
end;
$$;

create function public.link_note(p_note_id uuid, p_target_type link_target, p_target_id uuid, p_actor text default 'user')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v note_links;
begin
  perform private.assert_caller(p_actor);
  perform private.get_note(p_note_id);
  if p_target_id is null then
    perform private.raise_contract('LINK_TARGET_NOT_FOUND');
  end if;
  perform private.assert_owned(p_target_type::text, p_target_id, 'LINK_TARGET_NOT_FOUND');
  if p_target_type = 'note' and p_target_id = p_note_id then
    perform private.raise_contract('LINK_TARGET_NOT_FOUND', jsonb_build_object('reason', 'self link'));
  end if;

  select * into v from note_links
  where note_id = p_note_id and target_type = p_target_type and target_id = p_target_id and removed_at is null;
  if found then
    return to_jsonb(v);
  end if;

  update note_links set removed_at = null, updated_by = p_actor
  where id = (select id from note_links
              where note_id = p_note_id and target_type = p_target_type and target_id = p_target_id
              order by removed_at desc limit 1)
  returning * into v;
  if not found then
    insert into note_links (note_id, target_type, target_id, updated_by)
    values (p_note_id, p_target_type, p_target_id, p_actor)
    returning * into v;
  end if;
  return to_jsonb(v);
end;
$$;

create function public.unlink_note(p_note_id uuid, p_target_type link_target, p_target_id uuid, p_actor text default 'user')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v note_links;
begin
  perform private.assert_caller(p_actor);
  update note_links set removed_at = now(), updated_by = p_actor
  where owner_id = auth.uid() and note_id = p_note_id and target_type = p_target_type
    and target_id = p_target_id and removed_at is null
  returning * into v;
  if not found then
    perform private.raise_contract('LINK_NOT_FOUND');
  end if;
  return to_jsonb(v);
end;
$$;

-- Read-only: seeds older than p_days, with counts of what links to them.
create function public.stale_seeds(p_days int default 30, p_now timestamptz default now())
returns jsonb
language plpgsql
stable
security invoker
set search_path = public, extensions
as $$
begin
  perform private.assert_caller();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', n.id, 'title', n.title, 'body', left(n.body, 280), 'captured_at', n.captured_at,
      'project_id', n.project_id,
      'linked_notes', (select count(*) from note_links l where l.removed_at is null
                       and ((l.note_id = n.id and l.target_type = 'note') or (l.target_type = 'note' and l.target_id = n.id))),
      'linked_tasks', (select count(*) from note_links l where l.removed_at is null and l.note_id = n.id and l.target_type = 'task')
    ) order by n.captured_at)
    from notes n
    where n.kind = 'idea' and n.stage = 'seed' and n.archived_at is null
      and n.captured_at < p_now - make_interval(days => p_days)
  ), '[]'::jsonb);
end;
$$;

-- Read-only: nearest neighbours over notes, tasks, projects and people.
create function public.semantic_search(p_query_embedding halfvec(512), p_limit int default 10,
                                       p_include_archived boolean default false)
returns table (type text, id uuid, title text, snippet text, score float)
language plpgsql
stable
security invoker
set search_path = public, extensions
set hnsw.iterative_scan = strict_order
as $$
begin
  perform private.assert_caller();
  return query
  select * from (
    (select 'note'::text, n.id, coalesce(n.title, left(n.body, 80)), left(n.body, 200),
            (1 - (n.embedding <=> p_query_embedding))::float
     from notes n where n.embedding is not null and (p_include_archived or n.archived_at is null)
     order by n.embedding <=> p_query_embedding limit p_limit)
    union all
    (select 'task', t.id, t.title, left(coalesce(t.context, ''), 200), (1 - (t.embedding <=> p_query_embedding))::float
     from tasks t where t.embedding is not null and (p_include_archived or t.archived_at is null)
     order by t.embedding <=> p_query_embedding limit p_limit)
    union all
    (select 'project', p.id, p.name, left(coalesce(p.summary, ''), 200), (1 - (p.embedding <=> p_query_embedding))::float
     from projects p where p.embedding is not null
       and (p_include_archived or p.status not in ('completed', 'cancelled'))
     order by p.embedding <=> p_query_embedding limit p_limit)
    union all
    (select 'person', pe.id, pe.full_name, left(coalesce(pe.role, '') || ' ' || coalesce(pe.body, ''), 200),
            (1 - (pe.embedding <=> p_query_embedding))::float
     from people pe where pe.embedding is not null and (p_include_archived or pe.archived_at is null)
     order by pe.embedding <=> p_query_embedding limit p_limit)
  ) s
  order by 5 desc
  limit p_limit;
end;
$$;

-- Read-only: reciprocal rank fusion of full-text rank and cosine (Supabase's hybrid search pattern),
-- across the four embedded tables. A null query vector ranks on full text alone.
create function public.hybrid_search(p_query text, p_query_embedding halfvec(512) default null,
                                     p_limit int default 10, p_include_archived boolean default false,
                                     p_full_text_weight float default 1, p_semantic_weight float default 1,
                                     p_rrf_k int default 50)
returns table (type text, id uuid, title text, snippet text, score float)
language plpgsql
stable
security invoker
set search_path = public, extensions
set hnsw.iterative_scan = strict_order
as $$
declare
  v_q tsquery := websearch_to_tsquery('english', coalesce(p_query, ''));
  v_n int := greatest(p_limit, 1) * 2;
begin
  perform private.assert_caller();
  return query
  with
  docs as (
    select 'note'::text as type, n.id, coalesce(n.title, left(n.body, 80)) as title, left(n.body, 200) as snippet,
           n.fts, n.embedding
    from notes n where p_include_archived or n.archived_at is null
    union all
    select 'task', t.id, t.title, left(coalesce(t.context, ''), 200), t.fts, t.embedding
    from tasks t where p_include_archived or t.archived_at is null
    union all
    select 'project', p.id, p.name, left(coalesce(p.summary, ''), 200), p.fts, p.embedding
    from projects p where p_include_archived or p.status not in ('completed', 'cancelled')
    union all
    select 'person', pe.id, pe.full_name, left(coalesce(pe.role, '') || ' ' || coalesce(pe.body, ''), 200), pe.fts, pe.embedding
    from people pe where p_include_archived or pe.archived_at is null
  ),
  full_text as (
    select d.type, d.id, row_number() over (order by ts_rank_cd(d.fts, v_q) desc) as rank_ix
    from docs d where d.fts @@ v_q
    order by rank_ix limit v_n
  ),
  semantic as (
    select d.type, d.id, row_number() over (order by d.embedding <=> p_query_embedding) as rank_ix
    from docs d where p_query_embedding is not null and d.embedding is not null
    order by rank_ix limit v_n
  ),
  fused as (
    select coalesce(f.type, s.type) as type, coalesce(f.id, s.id) as id,
           coalesce(1.0 / (p_rrf_k + f.rank_ix), 0.0) * p_full_text_weight
         + coalesce(1.0 / (p_rrf_k + s.rank_ix), 0.0) * p_semantic_weight as score
    from full_text f full outer join semantic s on f.type = s.type and f.id = s.id
  )
  select fu.type, fu.id, d.title, d.snippet, fu.score::float
  from fused fu join docs d on d.type = fu.type and d.id = fu.id
  order by fu.score desc
  limit p_limit;
end;
$$;

-- Read-only: everything linked to a person, project, task or note, plus nearest neighbours.
create function public.related(p_type link_target, p_id uuid, p_limit int default 10)
returns jsonb
language plpgsql
stable
security invoker
set search_path = public, extensions
set hnsw.iterative_scan = strict_order
as $$
declare
  v_links jsonb;
  v_vec halfvec(512);
begin
  perform private.assert_caller();

  if p_type = 'person' then
    select embedding into v_vec from people where id = p_id;
    select coalesce(jsonb_agg(x), '[]') into v_links from (
      select 'task' as type, t.id, t.title, t.status::text as status, 'for_person' as via from tasks t
      where t.for_person_id = p_id and t.archived_at is null
      union all
      select 'agenda_item', a.id, a.body, case when a.discussed_at is null then 'open' else 'discussed' end, 'agenda'
      from agenda_items a where a.person_id = p_id and a.discussed_at is null
      union all
      select 'note', n.id, coalesce(n.title, left(n.body, 80)), n.kind::text, 'note_link'
      from note_links l join notes n on n.id = l.note_id
      where l.target_type = 'person' and l.target_id = p_id and l.removed_at is null and n.archived_at is null
      union all
      select 'glossary', g.id, g.term, g.kind::text, 'glossary_ref' from glossary g where g.ref_person_id = p_id
    ) x;
  elsif p_type = 'project' then
    select embedding into v_vec from projects where id = p_id;
    select coalesce(jsonb_agg(x), '[]') into v_links from (
      select 'task' as type, t.id, t.title, t.status::text as status, 'project' as via from tasks t
      where t.project_id = p_id and t.archived_at is null
      union all
      select 'note', n.id, coalesce(n.title, left(n.body, 80)), n.kind::text, 'project'
      from notes n where n.project_id = p_id and n.archived_at is null
      union all
      select 'note', n.id, coalesce(n.title, left(n.body, 80)), n.kind::text, 'note_link'
      from note_links l join notes n on n.id = l.note_id
      where l.target_type = 'project' and l.target_id = p_id and l.removed_at is null and n.archived_at is null
        and n.project_id is distinct from p_id
      union all
      select 'glossary', g.id, g.term, g.kind::text, 'glossary_ref' from glossary g where g.ref_project_id = p_id
    ) x;
  elsif p_type = 'task' then
    select embedding into v_vec from tasks where id = p_id;
    select coalesce(jsonb_agg(x), '[]') into v_links from (
      select 'note' as type, n.id, coalesce(n.title, left(n.body, 80)) as title, n.kind::text as status, 'note_link' as via
      from note_links l join notes n on n.id = l.note_id
      where l.target_type = 'task' and l.target_id = p_id and l.removed_at is null and n.archived_at is null
      union all
      select 'task_note', tn.id, left(tn.body, 80), null, 'task_note' from task_notes tn where tn.task_id = p_id
      union all
      select 'reminder', r.id, r.message, case when r.dismissed_at is null then 'open' else 'dismissed' end, 'reminder'
      from reminders r where r.task_id = p_id and r.dismissed_at is null
      union all
      select 'person', pe.id, pe.full_name, null, 'for_person'
      from tasks t join people pe on pe.id = t.for_person_id where t.id = p_id
      union all
      select 'project', pr.id, pr.name, pr.status::text, 'project'
      from tasks t join projects pr on pr.id = t.project_id where t.id = p_id
    ) x;
  elsif p_type = 'note' then
    select embedding into v_vec from notes where id = p_id;
    select coalesce(jsonb_agg(x), '[]') into v_links from (
      select l.target_type::text as type, l.target_id as id,
             coalesce((select pe.full_name from people pe where l.target_type = 'person' and pe.id = l.target_id),
                      (select pr.name from projects pr where l.target_type = 'project' and pr.id = l.target_id),
                      (select t.title from tasks t where l.target_type = 'task' and t.id = l.target_id),
                      (select coalesce(n.title, left(n.body, 80)) from notes n
                       where l.target_type = 'note' and n.id = l.target_id and n.archived_at is null)) as title,
             null::text as status, 'note_link' as via
      from note_links l where l.note_id = p_id and l.removed_at is null
      union all
      select 'note', n.id, coalesce(n.title, left(n.body, 80)), n.kind::text, 'linked_from'
      from note_links l join notes n on n.id = l.note_id
      where l.target_type = 'note' and l.target_id = p_id and l.removed_at is null and n.archived_at is null
    ) x where x.title is not null;
  end if;

  return jsonb_build_object(
    'links', coalesce(v_links, '[]'::jsonb),
    'neighbours', case when v_vec is null then '[]'::jsonb else coalesce((
      select jsonb_agg(s) from public.semantic_search(v_vec, p_limit + 1, false) s
      where not (s.type = p_type::text and s.id = p_id)), '[]'::jsonb) end
  );
end;
$$;

revoke execute on function public.set_idea_stage(uuid, idea_stage, text, text) from public, anon, authenticated, service_role;
revoke execute on function public.update_note(uuid, jsonb, text, boolean) from public, anon, authenticated, service_role;
revoke execute on function public.archive_note(uuid, text) from public, anon, authenticated, service_role;
revoke execute on function public.restore_note(uuid, text) from public, anon, authenticated, service_role;
revoke execute on function public.link_note(uuid, link_target, uuid, text) from public, anon, authenticated, service_role;
revoke execute on function public.unlink_note(uuid, link_target, uuid, text) from public, anon, authenticated, service_role;
revoke execute on function public.stale_seeds(int, timestamptz) from public, anon, authenticated, service_role;
revoke execute on function public.semantic_search(halfvec, int, boolean) from public, anon, authenticated, service_role;
revoke execute on function public.hybrid_search(text, halfvec, int, boolean, float, float, int) from public, anon, authenticated, service_role;
revoke execute on function public.related(link_target, uuid, int) from public, anon, authenticated, service_role;
grant execute on function public.set_idea_stage(uuid, idea_stage, text, text) to authenticated;
grant execute on function public.update_note(uuid, jsonb, text, boolean) to authenticated;
grant execute on function public.archive_note(uuid, text) to authenticated;
grant execute on function public.restore_note(uuid, text) to authenticated;
grant execute on function public.link_note(uuid, link_target, uuid, text) to authenticated;
grant execute on function public.unlink_note(uuid, link_target, uuid, text) to authenticated;
grant execute on function public.stale_seeds(int, timestamptz) to authenticated;
grant execute on function public.semantic_search(halfvec, int, boolean) to authenticated;
grant execute on function public.hybrid_search(text, halfvec, int, boolean, float, float, int) to authenticated;
grant execute on function public.related(link_target, uuid, int) to authenticated;
