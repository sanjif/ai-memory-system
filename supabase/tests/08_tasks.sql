-- Tasks and the clobber guard (SPEC §4.3, §4.10)
begin;
select no_plan();
\ir _helpers.psql

:as_claude
select set_config('t.a', public.capture('{"tasks":[{"title":"guarded task","context":"ctx"}]}'::jsonb, 'claude') -> 'task_ids' ->> 0, true);

-- clobber: another actor within 5 minutes
:as_chatgpt
select throws_ok($$ select public.update_task(current_setting('t.a')::uuid, '{"title":"chatgpt edit"}'::jsonb, 'chatgpt') $$,
                 'P0001', 'RECENT_EDIT_CONFLICT', 'other actor within 5 min conflicts');
select throws_ok($$ select public.complete_task(current_setting('t.a')::uuid, 'chatgpt') $$,
                 'P0001', 'RECENT_EDIT_CONFLICT', 'complete_task is guarded too');
select lives_ok($$ select public.update_task(current_setting('t.a')::uuid, '{"title":"forced"}'::jsonb, 'chatgpt', true) $$, 'p_force bypasses');
select is((select updated_by from public.tasks where id = current_setting('t.a')::uuid), 'chatgpt', 'forced edit recorded');
-- same actor is never blocked
select lives_ok($$ select public.update_task(current_setting('t.a')::uuid, '{"context":"again"}'::jsonb, 'chatgpt') $$, 'same actor not blocked');

-- conflict detail carries who and when
:as_admin
create temp table conflict_detail (detail text);
grant insert, select on conflict_detail to authenticated;
:as_claude
do $$ begin
  perform public.update_task(current_setting('t.a')::uuid, '{"title":"x"}'::jsonb, 'claude');
exception when sqlstate 'P0001' then
  declare d text; begin get stacked diagnostics d = pg_exception_detail; insert into conflict_detail values (d); end;
end $$;
select is((select detail::jsonb ->> 'updated_by' from conflict_detail), 'chatgpt', 'conflict detail names updated_by');
select ok((select detail::jsonb ? 'updated_at' from conflict_detail), 'conflict detail has updated_at');

-- at 6 minutes the edit goes through
:as_admin
update public.tasks set updated_at = now() - interval '6 minutes' where id = current_setting('t.a')::uuid;
:as_claude
select lives_ok($$ select public.update_task(current_setting('t.a')::uuid, '{"title":"after 6 min"}'::jsonb, 'claude') $$, 'at 6 min succeeds');

:as_admin
select throws_ok($$ select private.assert_not_recently_edited('people', gen_random_uuid(), 'claude') $$,
                 'P0001', 'UNKNOWN_GUARDED_TABLE', 'unknown table name raises');

-- update_task rejects unknown fields
:as_claude
select throws_ok($$ select public.update_task(current_setting('t.a')::uuid, '{"status":"done"}'::jsonb, 'claude') $$,
                 'P0001', 'UNKNOWN_FIELD', 'status cannot be patched');

-- cancel needs a reason; cancelled tasks leave stale and chase lists
select throws_ok($$ select public.cancel_task(current_setting('t.a')::uuid, '', 'claude') $$, 'P0001', 'CANCEL_REASON_REQUIRED', 'cancel without reason rejected');
select throws_ok($$ select public.cancel_task(current_setting('t.a')::uuid, null, 'claude') $$, 'P0001', 'CANCEL_REASON_REQUIRED', 'cancel with null reason rejected');
select set_config('t.w', public.capture('{"tasks":[{"title":"waiting task","status":"waiting"}]}'::jsonb, 'claude') -> 'task_ids' ->> 0, true);
:as_admin
update public.tasks set waiting_since = now() - interval '10 days', updated_at = now() - interval '40 days' where id = current_setting('t.w')::uuid;
:as_claude
select lives_ok($$ select public.cancel_task(current_setting('t.w')::uuid, 'no longer needed', 'claude') $$, 'cancel with reason');
select is((select status::text from public.tasks where id = current_setting('t.w')::uuid), 'cancelled', 'cancelled');
select ok(not exists (select 1 from public.stale_tasks() s where s.id = current_setting('t.w')::uuid), 'cancelled task not in stale_tasks');
:as_admin
select private.chase_waiting_tasks();
select is((select count(*)::int from public.reminders where task_id = current_setting('t.w')::uuid), 0, 'cancelled task not chased');

-- set_task_status
:as_claude
select throws_ok($$ select public.set_task_status(current_setting('t.a')::uuid, 'done', 'claude') $$, 'P0001', 'USE_DEDICATED_FUNCTION', 'done goes through complete_task');
select lives_ok($$ select public.set_task_status(current_setting('t.a')::uuid, 'waiting', 'claude') $$, 'set waiting');
select ok((select waiting_since is not null from public.tasks where id = current_setting('t.a')::uuid), 'waiting sets waiting_since');
select lives_ok($$ select public.set_task_status(current_setting('t.a')::uuid, 'active', 'claude') $$, 'back to active');
select ok((select waiting_since is null from public.tasks where id = current_setting('t.a')::uuid), 'leaving waiting clears waiting_since');

-- my_plate: four groups in order, archived left out
:as_user
select public.set_preferences('{"timezone":"America/New_York"}'::jsonb, 'user');
select public.capture('{"tasks":[
  {"title":"overdue one","due_date":"2026-11-20"},
  {"title":"this week","due_date":"2026-12-03"},
  {"title":"later","due_date":"2027-01-15"},
  {"title":"waiting one","status":"waiting"},
  {"title":"archived one","due_date":"2026-11-01"}]}'::jsonb, 'user');
:as_admin
update public.tasks set status = 'done', completed_at = now() - interval '9 days', archived_at = now() where title = 'archived one';
:as_user
select is((select jsonb_agg(g ->> 'group') from jsonb_array_elements(public.my_plate('2026-12-01 15:00+00')) g),
          '["overdue","due_this_week","waiting","rest"]'::jsonb, 'my_plate groups in order');
select is((public.my_plate('2026-12-01 15:00+00') -> 0 -> 'tasks' -> 0 ->> 'title'), 'overdue one', 'overdue group');
select is((public.my_plate('2026-12-01 15:00+00') -> 1 -> 'tasks' -> 0 ->> 'title'), 'this week', 'due-this-week group');
select ok(not (public.my_plate('2026-12-01 15:00+00')::text like '%archived one%'), 'archived task left out');
select ok(public.my_plate('2026-12-01 15:00+00')::text not like '%"embedding"%', 'embedding not returned');

-- stale_tasks: no context, or overdue
select ok(exists (select 1 from public.stale_tasks(30, '2026-12-01 15:00+00') s where s.title = 'overdue one'), 'overdue task is stale');

-- diff_external_tasks by id and by trigram
:as_admin
update public.tasks set external_source = 'linear', external_id = 'LIN-1' where title = 'later';
:as_user
select is((public.diff_external_tasks('linear', '[{"external_id":"LIN-1","title":"Later"},{"external_id":"LIN-2","title":"this week"},{"external_id":"LIN-3","title":"Something brand new"}]'::jsonb) -> 'matched' -> 0 ->> 'method'),
          'id', 'matched by external id');
select is((public.diff_external_tasks('linear', '[{"external_id":"LIN-1","title":"Later"},{"external_id":"LIN-2","title":"this week"},{"external_id":"LIN-3","title":"Something brand new"}]'::jsonb) -> 'matched' -> 1 ->> 'method'),
          'trigram', 'matched by trigram');
select is(jsonb_array_length(public.diff_external_tasks('linear', '[{"external_id":"LIN-3","title":"Something brand new"}]'::jsonb) -> 'new'), 1, 'new incoming task');
select is(jsonb_array_length(public.diff_external_tasks('linear', '[{"external_id":"LIN-3","title":"Something brand new"}]'::jsonb) -> 'missing'), 1, 'LIN-1 is missing from the incoming list');

select * from finish();
rollback;
