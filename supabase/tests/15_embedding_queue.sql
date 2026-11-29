-- Embedding queue triggers (SPEC §8.2, §4.10)
begin;
select no_plan();
\ir _helpers.psql

:as_admin
select set_config('t.q0', (select count(*)::text from pgmq.q_embedding_jobs), true);
:as_user
select set_config('t.n', public.capture('{"notes":[{"body":"queue me"}]}'::jsonb, 'user') -> 'note_ids' ->> 0, true);
:as_admin
select is((select count(*)::int from pgmq.q_embedding_jobs) - current_setting('t.q0')::int, 1, 'inserting a note sends one job');
select is((select message ->> 'table' from pgmq.q_embedding_jobs order by msg_id desc limit 1), 'notes', 'job names the table');
select is((select message ->> 'id' from pgmq.q_embedding_jobs order by msg_id desc limit 1), current_setting('t.n'), 'job names the row');

update public.notes set embedding = array_fill(0.1, array[512])::extensions.vector(512)::extensions.halfvec(512) where id = current_setting('t.n')::uuid;
select is((select count(*)::int from pgmq.q_embedding_jobs) - current_setting('t.q0')::int, 1, 'writing the embedding sends no job');
:as_user
select public.update_note(current_setting('t.n')::uuid, '{"body":"queue me again"}'::jsonb, 'user');
:as_admin
select is((select count(*)::int from pgmq.q_embedding_jobs) - current_setting('t.q0')::int, 2, 'updating body sends another');
select ok((select embedding is null from public.notes where id = current_setting('t.n')::uuid), 'and nulls the embedding');
:as_user
select public.archive_note(current_setting('t.n')::uuid, 'user');
:as_admin
select is((select count(*)::int from pgmq.q_embedding_jobs) - current_setting('t.q0')::int, 2, 'updating only archived_at sends none');
select ok(not exists (select 1 from pg_trigger where tgrelid = 'public.glossary'::regclass and tgname like 'embed%'), 'glossary has no embedding trigger');

select * from finish();
rollback;
