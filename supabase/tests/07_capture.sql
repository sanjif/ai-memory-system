-- capture (SPEC §4.2, §4.10)
begin;
select no_plan();
\ir _helpers.psql

:as_user
select set_config('t.jk', public.upsert_person('{"full_name":"Jane Kim","nicknames":["JK"]}'::jsonb, 'user') ->> 'id', true);

select set_config('t.res', public.capture(jsonb_build_object(
  'source', 'self',
  'notes', jsonb_build_array(jsonb_build_object('tmp_id', 'n1', 'kind', 'meeting', 'title', '1:1', 'body', 'Talked about Q1',
            'links', jsonb_build_array(jsonb_build_object('target_type', 'person', 'target_id', current_setting('t.jk'))))),
  'tasks', jsonb_build_array(jsonb_build_object('tmp_id', 't1', 'title', 'Send deck', 'due_date', '2026-12-04', 'note_tmp_id', 'n1',
            'for_person_id', current_setting('t.jk'))),
  'agenda_items', jsonb_build_array(jsonb_build_object('person_id', current_setting('t.jk'), 'body', 'Ask about budget', 'note_tmp_id', 'n1')),
  'reminders', jsonb_build_array(jsonb_build_object('remind_at', '2026-12-03T14:00:00Z', 'message', 'Deck', 'task_tmp_id', 't1'))
), 'user')::text, true);

select is(jsonb_array_length(current_setting('t.res')::jsonb -> 'note_ids'), 1, 'one note');
select is(jsonb_array_length(current_setting('t.res')::jsonb -> 'task_ids'), 1, 'one task');
select is(jsonb_array_length(current_setting('t.res')::jsonb -> 'agenda_item_ids'), 1, 'one agenda item');
select is(jsonb_array_length(current_setting('t.res')::jsonb -> 'reminder_ids'), 1, 'one reminder');
select is((select count(*)::int from public.note_links), 2, 'note linked to the person and to the task');
select is((select task_id::text from public.reminders), current_setting('t.res')::jsonb -> 'task_ids' ->> 0, 'reminder resolved task_tmp_id');
select is((select source_note_id::text from public.agenda_items), current_setting('t.res')::jsonb -> 'note_ids' ->> 0, 'agenda item resolved note_tmp_id');

-- an invalid reminder rolls back everything in the payload
select throws_ok($$ select public.capture('{"notes":[{"body":"should not exist"}],"tasks":[{"title":"nor this"}],"reminders":[{"message":"no time"}]}'::jsonb, 'user') $$,
                 'P0001', 'INVALID_REMINDER', 'invalid reminder raises');
select is((select count(*)::int from public.notes where body = 'should not exist'), 0, 'zero rows written on failure');
select is((select count(*)::int from public.tasks where title = 'nor this'), 0, 'zero tasks written on failure');

-- P0-7: third-party content needs confirmation
select throws_ok($$ select public.capture('{"source":"transcript","confirmed":false,"tasks":[{"title":"from transcript"}]}'::jsonb, 'user') $$,
                 'P0001', 'CAPTURE_UNCONFIRMED', 'transcript without confirmation rejected');
select throws_ok($$ select public.capture('{"source":"email","tasks":[{"title":"from email"}]}'::jsonb, 'user') $$,
                 'P0001', 'CAPTURE_UNCONFIRMED', 'email with confirmed missing rejected');
select lives_ok($$ select public.capture('{"source":"transcript","confirmed":true,"tasks":[{"title":"confirmed"}]}'::jsonb, 'user') $$,
                'confirmed transcript accepted');
select is((select source::text from public.tasks where title = 'confirmed'), 'transcript', 'source recorded');

select throws_ok($$ select public.capture('{"tasks":[{"title":"x","project_id":"00000000-0000-4000-8000-000000000999"}]}'::jsonb, 'user') $$,
                 'P0001', 'REFERENCE_NOT_FOUND', 'unknown project id rejected');
select throws_ok($$ select public.capture('{"notes":[{"body":"x","links":[{"target_type":"task","target_id":"00000000-0000-4000-8000-000000000999"}]}]}'::jsonb, 'user') $$,
                 'P0001', 'LINK_TARGET_NOT_FOUND', 'unknown link target rejected');
select throws_ok($$ select public.capture('{"tasks":[{"title":"x","note_tmp_id":"nope"}]}'::jsonb, 'user') $$,
                 'P0001', 'UNKNOWN_TMP_ID', 'unknown tmp id rejected');
select throws_ok($$ select public.capture('{"tasks":[{"title":"x"}],"bogus":1}'::jsonb, 'user') $$,
                 'P0001', 'INVALID_PAYLOAD', 'unknown payload key rejected');
select public.capture('{"notes":[{"kind":"idea","body":"what if"}]}'::jsonb, 'user');
select is((select stage::text from public.notes n where n.body = 'what if'), 'seed', 'an idea starts as a seed');

select * from finish();
rollback;
