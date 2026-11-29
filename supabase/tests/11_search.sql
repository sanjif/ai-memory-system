-- Search (SPEC §4.5, §4.10)
begin;
select no_plan();
\ir _helpers.psql

:as_user
select public.capture('{"tasks":[{"title":"Renew the Zephyr licence"}],"notes":[{"title":"Zephyr","body":"vendor notes about zephyr"}]}'::jsonb, 'user');
select public.upsert_project('{"name":"Zephyr rollout","summary":"move to zephyr"}'::jsonb, 'user');
select public.upsert_person('{"full_name":"Zed Person","nicknames":["Zed"],"body":"owns zephyr"}'::jsonb, 'user');

select ok((select embedding is null from public.tasks where title = 'Renew the Zephyr licence'), 'task has no embedding yet');
select is((select count(*)::int from public.hybrid_search('licence') where type = 'task'), 1, 'task found by a word in its title with no embedding');
select is((select array_agg(distinct type order by type) from public.hybrid_search('zephyr', null, 20)), array['note','person','project','task'],
          'null query vector: full-text matches from all four tables');

-- semantic path: one-hot vectors so the nearest neighbour is known
:as_admin
update public.notes set embedding = (array_fill(0::real, array[511]) || array[1::real])::extensions.vector(512)::extensions.halfvec(512);
update public.tasks set embedding = (array[1::real] || array_fill(0::real, array[511]))::extensions.vector(512)::extensions.halfvec(512);
:as_user
select is((select type from public.semantic_search((array_fill(0::real, array[511]) || array[1::real])::extensions.vector(512)::extensions.halfvec(512), 1)), 'note',
          'semantic_search returns the nearest row');
select is((select type from public.hybrid_search('nomatchword', (array[1::real] || array_fill(0::real, array[511]))::extensions.vector(512)::extensions.halfvec(512), 1)), 'task',
          'hybrid_search ranks on the vector when full text has no hit');

select * from finish();
rollback;
