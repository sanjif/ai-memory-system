-- Constraints and decode (SPEC §4.1, §4.10)
begin;
select no_plan();
\ir _helpers.psql

:as_admin
select throws_ok($$ insert into public.people (owner_id, full_name, nicknames) values ('00000000-0000-4000-8000-00000000a11c', 'No Nick', '{}') $$,
                 '23514', null, 'empty nicknames rejected');
insert into public.glossary (owner_id, term, kind, meaning) values (:'owner_id', 'SOW', 'acronym', 'statement of work');
select throws_ok($$ insert into public.glossary (owner_id, term, kind, meaning) values ('00000000-0000-4000-8000-00000000a11c', 'sow', 'acronym', 'dup') $$,
                 '23505', null, 'duplicate glossary term (case-insensitive) rejected');
select throws_ok($$ select 'urgent'::public.task_status $$, '22P02', null, 'enum rejects unknown value');

:as_user
select throws_ok($$ select public.upsert_person('{"full_name":"No Nick"}'::jsonb, 'user') $$, 'P0001', 'NICKNAMES_REQUIRED', 'upsert_person requires nicknames');
select set_config('t.jk', public.upsert_person('{"full_name":"Jane Kim","nicknames":["JK"]}'::jsonb, 'user') ->> 'id', true);
select public.upsert_project('{"name":"Atlas Migration","aliases":["atlas"]}'::jsonb, 'user');

select is(public.decode(array['JK']) -> 'matches' -> 0 ->> 'id', current_setting('t.jk'), 'JK resolves to the person');
select is(public.decode(array['jk']) -> 'matches' -> 0 ->> 'confidence', 'exact', 'case-insensitive exact match');
select is(jsonb_array_length(public.decode(array['JK']) -> 'gaps'), 0, 'no gap for JK');
select ok((select last_referenced_at is not null from public.people where id = current_setting('t.jk')::uuid), 'last_referenced_at bumped');
select is(public.decode(array['XYZZY']) -> 'gaps', '["XYZZY"]'::jsonb, 'unknown token is a gap');
select is(public.decode(array['atlas']) -> 'matches' -> 0 ->> 'type', 'project', 'project alias resolves');
select is(public.decode(array['SOW']) -> 'matches' -> 0 ->> 'type', 'glossary', 'glossary term resolves');
select is(public.decode(array['Jane Kimm']) -> 'matches' -> 0 ->> 'confidence', 'trigram', 'one-letter typo resolves by trigram');
select is(public.decode(array['Jane Kimm']) -> 'matches' -> 0 ->> 'id', current_setting('t.jk'), 'trigram match is the right person');
select is(jsonb_array_length(public.decode(array['JK','atlas','nope']) -> 'matches'), 2, 'mixed tokens: two matches');

-- 50 tokens against 1k-row tables in under 50 ms
:as_admin
insert into public.people (owner_id, full_name, nicknames)
  select :'owner_id', 'Person ' || i, array['p' || i] from generate_series(1, 1000) i;
insert into public.projects (owner_id, name) select :'owner_id', 'Project ' || i from generate_series(1, 1000) i;
insert into public.glossary (owner_id, term, kind, meaning) select :'owner_id', 'TERM' || i, 'acronym', 'meaning ' || i from generate_series(1, 1000) i;
analyze public.people; analyze public.projects; analyze public.glossary;
:as_user
select set_config('t.t0', clock_timestamp()::text, true);
select public.decode(array(select 'p' || (i * 13) from generate_series(1, 50) i));
select cmp_ok(extract(epoch from clock_timestamp() - current_setting('t.t0')::timestamptz) * 1000, '<', 50::numeric, '50 tokens decode in under 50 ms');

select * from finish();
rollback;
