-- updated_at moves on content edits only (SPEC §3, §4.10)
begin;
select no_plan();
\ir _helpers.psql

:as_user
select set_config('t.task', public.capture('{"tasks":[{"title":"bookkeeping test"}]}'::jsonb, 'user') -> 'task_ids' ->> 0, true);
select set_config('t.person', public.upsert_person('{"full_name":"Jane Kim","nicknames":["JK"]}'::jsonb, 'user') ->> 'id', true);
:as_admin
update public.tasks  set updated_at = '2026-01-01', updated_by = 'user' where id = current_setting('t.task')::uuid;
update public.people set updated_at = '2026-01-01', updated_by = 'user' where id = current_setting('t.person')::uuid;

update public.tasks set embedding = array_fill(0.1, array[512])::extensions.vector(512)::extensions.halfvec(512)
where id = current_setting('t.task')::uuid;
select is((select updated_at from public.tasks where id = current_setting('t.task')::uuid), '2026-01-01'::timestamptz, 'writing embedding leaves updated_at');
update public.tasks set archived_at = now() where id = current_setting('t.task')::uuid;
select is((select updated_at from public.tasks where id = current_setting('t.task')::uuid), '2026-01-01'::timestamptz, 'writing archived_at leaves updated_at');
update public.people set is_hot = true, last_referenced_at = now() where id = current_setting('t.person')::uuid;
select is((select updated_at from public.people where id = current_setting('t.person')::uuid), '2026-01-01'::timestamptz, 'writing is_hot / last_referenced_at leaves updated_at');
update public.tasks set archived_at = null where id = current_setting('t.task')::uuid;

:as_chatgpt
select public.decode(array['JK'], 'chatgpt');
:as_admin
select is((select updated_at from public.people where id = current_setting('t.person')::uuid), '2026-01-01'::timestamptz, 'a decode hit does not move updated_at');
select is((select updated_by from public.people where id = current_setting('t.person')::uuid), 'user', 'a decode hit does not move updated_by');

:as_claude
select public.update_task(current_setting('t.task')::uuid, '{"title":"renamed"}'::jsonb, 'claude');
:as_admin
select ok((select updated_at from public.tasks where id = current_setting('t.task')::uuid) > '2026-01-01'::timestamptz, 'editing title moves updated_at');
select is((select updated_by from public.tasks where id = current_setting('t.task')::uuid), 'claude', 'editing title moves updated_by');

select * from finish();
rollback;
