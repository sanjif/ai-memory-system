-- Exports and dashboard list reads (SPEC §4.9, §4.10)
begin;
select no_plan();
\ir _helpers.psql

:as_user
select public.set_preferences('{"timezone":"America/New_York","me":"Sanji, product lead","items":["Short replies"]}'::jsonb, 'user');
select set_config('t.p', public.upsert_person('{"full_name":"Tom Baker","nicknames":["Tom"],"role":"Eng lead"}'::jsonb, 'user') ->> 'id', true);
select public.capture(jsonb_build_object('tasks', jsonb_build_array(
  jsonb_build_object('title', 'Send deck', 'context', 'Q1 plan', 'due_date', '2026-12-04', 'for_person_id', current_setting('t.p')),
  jsonb_build_object('title', 'Legal review', 'status', 'waiting'),
  jsonb_build_object('title', 'Rewrite docs', 'status', 'someday'),
  jsonb_build_object('title', 'Old thing'),
  jsonb_build_object('title', 'Dropped thing'))), 'user');
select public.complete_task((select id from public.tasks where title = 'Old thing'), 'user');
select public.cancel_task((select id from public.tasks where title = 'Dropped thing'), 'superseded', 'user');

select set_config('t.md', public.export_tasks_md(), true) is not null as _ \gset
select matches(current_setting('t.md'), '^# Tasks\n', 'starts with # Tasks');
select matches(current_setting('t.md'), '## Active\n\n- \[ \] \*\*Send deck\*\* - Q1 plan; for Tom Baker; due 2026-12-04', 'active line');
select matches(current_setting('t.md'), '## Waiting On\n\n- \[ \] \*\*Legal review\*\*', 'waiting section');
select matches(current_setting('t.md'), '## Someday\n\n- \[ \] \*\*Rewrite docs\*\*', 'someday section');
select matches(current_setting('t.md'), '- \[x\] ~~Old thing~~ \(\d{4}-\d{2}-\d{2}\)', 'done line');
select matches(current_setting('t.md'), '- \[x\] ~~Dropped thing~~ \(\d{4}-\d{2}-\d{2}, cancelled: superseded\)', 'cancelled line');

select public.decode(array['Tom']);
:as_admin
select private.refresh_hot_set();
:as_user
select set_config('t.hot', public.export_hot_md(), true) is not null as _ \gset
select matches(current_setting('t.hot'), '## Me\n\nSanji, product lead', 'me section');
select matches(current_setting('t.hot'), '\| \*\*Tom\*\* \| Tom Baker, Eng lead \|', 'people table row');
select matches(current_setting('t.hot'), '## Preferences\n\n- Short replies', 'preferences');

-- lists return only the owner's rows, with updated_at and updated_by
:as_admin
insert into public.tasks (owner_id, title) values (:'other_id', 'not mine');
insert into public.notes (owner_id, body) values (:'other_id', 'not mine');
:as_user
select is(jsonb_array_length(public.list_tasks()), 5, 'list_tasks: owner rows only');
select is(jsonb_array_length(public.list_tasks(array['done','cancelled']::public.task_status[])), 2, 'list_tasks: closed statuses for the archive view');
select is((select count(*)::int from jsonb_array_elements(public.list_tasks()) t where t ? 'updated_by' and t ? 'updated_at' and not t ? 'embedding'), 5, 'rows carry updated_at and updated_by, not embedding');
select is(jsonb_array_length(public.list_tasks(p_limit => 2)), 2, 'p_limit pages');
select is(jsonb_array_length(public.list_notes()), 0, 'list_notes: owner rows only');
select is(jsonb_array_length(public.list_people()), 1, 'list_people');
select is((public.list_people() -> 0 ->> 'open_agenda_count')::int, 0, 'list_people carries open agenda counts');
select is(jsonb_array_length(public.list_projects()), 0, 'list_projects');
select is(jsonb_array_length(public.list_glossary()), 0, 'list_glossary');
select is(jsonb_array_length(public.list_reminders()), 0, 'list_reminders');
select is(public.get_preferences() ->> 'timezone', 'America/New_York', 'get_preferences');
select throws_ok($$ select public.get_note(gen_random_uuid()) $$, 'P0001', 'NOTE_NOT_FOUND', 'get_note on a missing id');

select * from finish();
rollback;
