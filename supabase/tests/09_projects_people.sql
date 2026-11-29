-- Projects, people, glossary (SPEC §4.4, §4.10)
begin;
select no_plan();
\ir _helpers.psql

:as_user
select set_config('t.p', public.upsert_project('{"name":"Atlas","aliases":["atl"]}'::jsonb, 'user') ->> 'id', true);
select is((public.upsert_project('{"name":"atlas","aliases":["A2"]}'::jsonb, 'user') ->> 'id'), current_setting('t.p'), 'upsert on name is case-insensitive');
select is((select aliases from public.projects where id = current_setting('t.p')::uuid), array['atl','A2'], 'aliases merged');
select throws_ok($$ select public.upsert_project('{"name":"Atlas","status":"completed"}'::jsonb, 'user') $$, 'P0001', 'USE_CLOSE_PROJECT', 'closing goes through close_project');

select set_config('t.n', public.capture(jsonb_build_object(
  'tasks', jsonb_build_array(
    jsonb_build_object('title', 'open one', 'project_id', current_setting('t.p')),
    jsonb_build_object('title', 'waiting one', 'status', 'waiting', 'project_id', current_setting('t.p'))),
  'notes', jsonb_build_array(jsonb_build_object('body', 'project note',
    'links', jsonb_build_array(jsonb_build_object('target_type', 'project', 'target_id', current_setting('t.p')))))
), 'user') -> 'note_ids' ->> 0, true);

select throws_ok($$ select public.close_project(current_setting('t.p')::uuid, 'completed', '', 'cancel', 'user') $$, 'P0001', 'CLOSE_REASON_REQUIRED', 'reason required');
select throws_ok($$ select public.close_project(current_setting('t.p')::uuid, 'paused', 'x', 'cancel', 'user') $$, 'P0001', 'INVALID_PROJECT_STATUS', 'status must be completed or cancelled');
select throws_ok($$ select public.close_project(current_setting('t.p')::uuid, 'completed', 'x', 'delete', 'user') $$, 'P0001', 'INVALID_OPEN_TASK_POLICY', 'policy must be cancel or someday');
select lives_ok($$ select public.close_project(current_setting('t.p')::uuid, 'completed', 'shipped', 'cancel', 'user') $$, 'close project');
select is((select count(*)::int from public.tasks where project_id = current_setting('t.p')::uuid and status = 'cancelled'), 2, 'open tasks cancelled in the same transaction');
select is((select cancel_reason from public.tasks where title = 'open one'), 'project closed: shipped', 'cancel reason recorded');
select is((select jsonb_array_length(public.related('project', current_setting('t.p')::uuid) -> 'links') > 0), true, 'note links still resolve');
select is((select close_reason from public.projects where id = current_setting('t.p')::uuid), 'shipped', 'close reason stored');

-- someday policy
select set_config('t.p2', public.upsert_project('{"name":"Beacon"}'::jsonb, 'user') ->> 'id', true);
select public.capture(jsonb_build_object('tasks', jsonb_build_array(jsonb_build_object('title', 'beacon task', 'project_id', current_setting('t.p2')))), 'user');
select public.close_project(current_setting('t.p2')::uuid, 'cancelled', 'deprioritised', 'someday', 'user');
select is((select status::text from public.tasks where title = 'beacon task'), 'someday', 'someday policy parks open tasks');

-- people
select set_config('t.keep', public.upsert_person('{"full_name":"Tom Baker","nicknames":["Tom"]}'::jsonb, 'user') ->> 'id', true);
select set_config('t.drop', public.upsert_person('{"full_name":"Thomas Baker","nicknames":["TB"]}'::jsonb, 'user') ->> 'id', true);
select is(public.upsert_person('{"full_name":"tom baker","nicknames":["TomB"]}'::jsonb, 'user') -> 'nicknames', '["Tom","TomB"]'::jsonb, 'nicknames merged on update');
select public.capture(jsonb_build_object(
  'tasks', jsonb_build_array(jsonb_build_object('title', 'for thomas', 'for_person_id', current_setting('t.drop'))),
  'agenda_items', jsonb_build_array(jsonb_build_object('person_id', current_setting('t.drop'), 'body', 'ask thomas')),
  'notes', jsonb_build_array(jsonb_build_object('body', 'about both', 'links', jsonb_build_array(
    jsonb_build_object('target_type', 'person', 'target_id', current_setting('t.drop')),
    jsonb_build_object('target_type', 'person', 'target_id', current_setting('t.keep')))))), 'user');
select lives_ok($$ select public.merge_people(current_setting('t.keep')::uuid, current_setting('t.drop')::uuid, 'user') $$, 'merge people');
select is((select for_person_id::text from public.tasks where title = 'for thomas'), current_setting('t.keep'), 'tasks re-pointed');
select is((select person_id::text from public.agenda_items where body = 'ask thomas'), current_setting('t.keep'), 'agenda re-pointed');
select is((select count(*)::int from public.note_links where target_id = current_setting('t.keep')::uuid and removed_at is null), 1, 'one live link to the kept person');
select ok((select archived_at is not null from public.people where id = current_setting('t.drop')::uuid), 'dropped person archived, not deleted');
select ok((select 'TB' = any (nicknames) and 'Thomas Baker' = any (nicknames) from public.people where id = current_setting('t.keep')::uuid), 'nicknames carried over');
select throws_ok($$ select public.merge_people(current_setting('t.keep')::uuid, current_setting('t.keep')::uuid, 'user') $$, 'P0001', 'MERGE_SAME_PERSON', 'cannot merge a person into itself');

-- glossary
select throws_ok($$ select public.upsert_glossary('{"term":"QBR","kind":"acronym"}'::jsonb, 'user') $$, 'P0001', 'MEANING_REQUIRED', 'meaning required');
select lives_ok($$ select public.upsert_glossary('{"term":"QBR","kind":"acronym","meaning":"quarterly business review"}'::jsonb, 'user') $$, 'glossary insert');
select is((public.upsert_glossary('{"term":"qbr","meaning":"QBR meeting"}'::jsonb, 'user') ->> 'meaning'), 'QBR meeting', 'unique on term: update');
select is((select count(*)::int from public.glossary), 1, 'still one term');

select * from finish();
rollback;
