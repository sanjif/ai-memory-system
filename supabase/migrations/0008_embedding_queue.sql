-- 0008 — embedding queue and triggers (SPEC §8.2, first half).
-- The queue, the content functions and the triggers land in Phase 1 so the schema is complete and
-- the §4.10 queue tests run. util.process_embeddings, the cron job and the embed worker are Phase 3.

select pgmq.create('embedding_jobs');

-- Content functions: the text each table embeds (same text as its fts column).
create function util.note_embedding_input(r public.notes) returns text
language sql immutable set search_path = '' as $$ select coalesce(r.title, '') || E'\n\n' || r.body $$;
create function util.task_embedding_input(r public.tasks) returns text
language sql immutable set search_path = '' as $$ select r.title || E'\n\n' || coalesce(r.context, '') $$;
create function util.project_embedding_input(r public.projects) returns text
language sql immutable set search_path = '' as $$ select r.name || E'\n\n' || coalesce(r.summary, '') $$;
create function util.person_embedding_input(r public.people) returns text
language sql immutable set search_path = '' as $$
  select r.full_name || E'\n' || coalesce(r.role, '') || E'\n\n' || coalesce(r.body, '')
$$;

-- Trigger: send one job naming the row, its content function and its embedding column.
create function util.queue_embeddings()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  content_function text := tg_argv[0];
  embedding_column text := tg_argv[1];
begin
  perform pgmq.send(
    queue_name => 'embedding_jobs',
    msg => jsonb_build_object(
      'id', new.id,
      'schema', tg_table_schema,
      'table', tg_table_name,
      'contentFunction', content_function,
      'embeddingColumn', embedding_column
    )
  );
  return new;
end;
$$;

-- Trigger: null a column in a before-update trigger, so a stale vector is never searched.
create function util.clear_column()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  clear_column text := tg_argv[0];
begin
  new := new operator(extensions.#=) extensions.hstore(clear_column, null);
  return new;
end;
$$;

create trigger embed_on_insert after insert on public.notes
  for each row execute function util.queue_embeddings('util.note_embedding_input', 'embedding');
create trigger embed_on_update after update of title, body on public.notes
  for each row when (old.title is distinct from new.title or old.body is distinct from new.body)
  execute function util.queue_embeddings('util.note_embedding_input', 'embedding');
create trigger clear_embedding_on_update before update of title, body on public.notes
  for each row when (old.title is distinct from new.title or old.body is distinct from new.body)
  execute function util.clear_column('embedding');

create trigger embed_on_insert after insert on public.tasks
  for each row execute function util.queue_embeddings('util.task_embedding_input', 'embedding');
create trigger embed_on_update after update of title, context on public.tasks
  for each row when (old.title is distinct from new.title or old.context is distinct from new.context)
  execute function util.queue_embeddings('util.task_embedding_input', 'embedding');
create trigger clear_embedding_on_update before update of title, context on public.tasks
  for each row when (old.title is distinct from new.title or old.context is distinct from new.context)
  execute function util.clear_column('embedding');

create trigger embed_on_insert after insert on public.projects
  for each row execute function util.queue_embeddings('util.project_embedding_input', 'embedding');
create trigger embed_on_update after update of name, summary on public.projects
  for each row when (old.name is distinct from new.name or old.summary is distinct from new.summary)
  execute function util.queue_embeddings('util.project_embedding_input', 'embedding');
create trigger clear_embedding_on_update before update of name, summary on public.projects
  for each row when (old.name is distinct from new.name or old.summary is distinct from new.summary)
  execute function util.clear_column('embedding');

create trigger embed_on_insert after insert on public.people
  for each row execute function util.queue_embeddings('util.person_embedding_input', 'embedding');
create trigger embed_on_update after update of full_name, role, body on public.people
  for each row when (old.full_name is distinct from new.full_name or old.role is distinct from new.role or old.body is distinct from new.body)
  execute function util.queue_embeddings('util.person_embedding_input', 'embedding');
create trigger clear_embedding_on_update before update of full_name, role, body on public.people
  for each row when (old.full_name is distinct from new.full_name or old.role is distinct from new.role or old.body is distinct from new.body)
  execute function util.clear_column('embedding');

revoke execute on function util.note_embedding_input(public.notes)       from public, anon, authenticated, service_role;
revoke execute on function util.task_embedding_input(public.tasks)       from public, anon, authenticated, service_role;
revoke execute on function util.project_embedding_input(public.projects) from public, anon, authenticated, service_role;
revoke execute on function util.person_embedding_input(public.people)    from public, anon, authenticated, service_role;
revoke execute on function util.queue_embeddings() from public, anon, authenticated, service_role;
revoke execute on function util.clear_column()     from public, anon, authenticated, service_role;
