-- Agenda (SPEC §4.6, §4.10)
begin;
select no_plan();
\ir _helpers.psql

:as_user
select set_config('t.p', public.upsert_person('{"full_name":"Tom Baker","nicknames":["Tom"]}'::jsonb, 'user') ->> 'id', true);
select throws_ok($$ select public.add_agenda_item(null, 'x', null, null, 'user') $$, 'P0001', 'PERSON_REQUIRED', 'person required');
select set_config('t.a1', public.add_agenda_item(current_setting('t.p')::uuid, 'Budget', null, null, 'user') ->> 'id', true);
select set_config('t.a2', public.add_agenda_item(current_setting('t.p')::uuid, 'Hiring', null, null, 'user') ->> 'id', true);
select set_config('t.a3', public.add_agenda_item(current_setting('t.p')::uuid, 'Offsite', null, null, 'user') ->> 'id', true);
select public.capture(jsonb_build_object(
  'tasks', jsonb_build_array(jsonb_build_object('title', 'send Tom the plan', 'for_person_id', current_setting('t.p')),
                             jsonb_build_object('title', 'Tom to review', 'status', 'waiting', 'for_person_id', current_setting('t.p'))),
  'notes', jsonb_build_array(jsonb_build_object('kind', 'meeting', 'body', 'last 1:1',
    'links', jsonb_build_array(jsonb_build_object('target_type', 'person', 'target_id', current_setting('t.p')))))), 'user');

select is(jsonb_array_length(public.agenda_for(current_setting('t.p')::uuid) -> 'open_items'), 3, 'three open items');
select is(public.agenda_for(current_setting('t.p')::uuid) -> 'open_items' -> 0 ->> 'body', 'Budget', 'oldest first');
select is(jsonb_array_length(public.agenda_for(current_setting('t.p')::uuid) -> 'open_tasks'), 1, 'open tasks');
select is(jsonb_array_length(public.agenda_for(current_setting('t.p')::uuid) -> 'waiting_tasks'), 1, 'waiting tasks');
select is(public.agenda_for(current_setting('t.p')::uuid) -> 'last_meeting_note' ->> 'body', 'last 1:1', 'last meeting note');

select throws_ok($$ select public.close_agenda_items(current_setting('t.p')::uuid, array[current_setting('t.a1')::uuid], array[]::text[], '{}', 'user') $$,
                 'P0001', 'ARRAY_LENGTH_MISMATCH', 'arrays must be equal length');
select lives_ok($$ select public.close_agenda_items(current_setting('t.p')::uuid, array[current_setting('t.a1')::uuid], array['agreed'], array[current_setting('t.a2')::uuid], 'user') $$,
                'close with one discussed and one deferred');
select is((select outcome from public.agenda_items where id = current_setting('t.a1')::uuid), 'agreed', 'outcome recorded');
select is((select deferred_count from public.agenda_items where id = current_setting('t.a2')::uuid), 1, 'deferred count incremented');

:as_admin
update public.agenda_items set deferred_count = 3 where id = current_setting('t.a2')::uuid;
:as_user
select is((select (i ->> 'flagged')::boolean from jsonb_array_elements(public.agenda_for(current_setting('t.p')::uuid) -> 'open_items') i where i ->> 'id' = current_setting('t.a2')), true, 'deferred 3 times is flagged');
select is(jsonb_array_length(public.stale_agenda_items()), 1, 'stale: deferred ≥ 3');
:as_admin
update public.agenda_items set created_at = now() - interval '61 days' where id = current_setting('t.a3')::uuid;
:as_user
select is(jsonb_array_length(public.stale_agenda_items()), 2, 'stale: open > 60 days');

select throws_ok($$ select public.drop_agenda_item(current_setting('t.a3')::uuid, '', 'user') $$, 'P0001', 'DROP_REASON_REQUIRED', 'drop needs a reason');
select lives_ok($$ select public.drop_agenda_item(current_setting('t.a3')::uuid, 'moot', 'user') $$, 'drop with a reason');
select is((select outcome from public.agenda_items where id = current_setting('t.a3')::uuid), 'dropped: moot', 'dropped outcome');

select * from finish();
rollback;
