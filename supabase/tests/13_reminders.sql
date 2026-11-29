-- Reminders (SPEC §4.7, §4.10)
begin;
select no_plan();
\ir _helpers.psql

:as_user
select public.set_preferences('{"timezone":"America/New_York"}'::jsonb, 'user');
select set_config('t.r', public.capture('{"reminders":[{"remind_at":"2027-03-08T14:00:00Z","message":"weekly sync","recurrence":"FREQ=WEEKLY"}]}'::jsonb, 'user') -> 'reminder_ids' ->> 0, true);
select throws_ok($$ select public.capture('{"reminders":[{"remind_at":"2027-03-08T14:00:00Z","message":"x","recurrence":"FREQ=HOURLY"}]}'::jsonb, 'user') $$,
                 'P0001', 'INVALID_RECURRENCE', 'capture rejects FREQ=HOURLY');

:as_admin
select is(private.fire_due_reminders('2027-03-08 14:00:30+00'), 1, 'one reminder fired');
select ok((select fired_at is not null from public.reminders where id = current_setting('t.r')::uuid), 'fired_at set');
select is((select remind_at from public.reminders where id <> current_setting('t.r')::uuid and message = 'weekly sync'),
          '2027-03-15 09:00 America/New_York'::timestamptz, 'next weekly occurrence at 09:00 New York');
select is((select count(*)::int from public.job_runs where job = 'fire-reminders'), 1, 'run logged');

:as_user
select is(jsonb_array_length(public.due_reminders('2027-03-08 15:00+00')), 1, 'fired reminder is due');
select lives_ok($$ select public.snooze_reminder(current_setting('t.r')::uuid, now() + interval '1 hour', 'user') $$, 'snooze');
select is(jsonb_array_length(public.due_reminders(now())), 0, 'snoozed reminder not returned');
select throws_ok($$ select public.snooze_reminder(current_setting('t.r')::uuid, now() - interval '1 hour', 'user') $$, 'P0001', 'SNOOZE_UNTIL_IN_PAST', 'cannot snooze into the past');

-- update_reminder
select lives_ok($$ select public.update_reminder(current_setting('t.r')::uuid, jsonb_build_object('remind_at', now() + interval '2 days'), 'user') $$, 'move later');
select ok((select fired_at is null and snoozed_until is null from public.reminders where id = current_setting('t.r')::uuid), 'moving later clears fired_at and snoozed_until');
:as_admin
select private.fire_due_reminders(now() + interval '3 days');
select ok((select fired_at is not null from public.reminders where id = current_setting('t.r')::uuid), 'it fires again at the new time');
:as_user
select throws_ok($$ select public.update_reminder(current_setting('t.r')::uuid, '{"recurrence":"FREQ=HOURLY"}'::jsonb, 'user') $$, 'P0001', 'INVALID_RECURRENCE', 'FREQ=HOURLY rejected');
select throws_ok($$ select public.update_reminder(current_setting('t.r')::uuid, '{"message":""}'::jsonb, 'user') $$, 'P0001', 'REMINDER_MESSAGE_REQUIRED', 'empty message rejected');
select throws_ok($$ select public.update_reminder(current_setting('t.r')::uuid, '{"channel":"email"}'::jsonb, 'user') $$, 'P0001', 'UNKNOWN_FIELD', 'unknown key rejected');
select lives_ok($$ select public.update_reminder(current_setting('t.r')::uuid, '{"recurrence":null}'::jsonb, 'user') $$, 'null recurrence removes the repeat');
select ok((select recurrence is null from public.reminders where id = current_setting('t.r')::uuid), 'repeat removed');
select lives_ok($$ select public.dismiss_reminder(current_setting('t.r')::uuid, 'user') $$, 'dismiss');
select throws_ok($$ select public.update_reminder(current_setting('t.r')::uuid, '{"message":"x"}'::jsonb, 'user') $$, 'P0001', 'REMINDER_DISMISSED', 'dismissed reminder cannot be edited');

-- a bad stored rule is logged, not silently dropped
:as_admin
insert into public.reminders (owner_id, remind_at, message, recurrence) values (:'owner_id', now() - interval '1 minute', 'bad rule', 'FREQ=YEARLY');
select private.fire_due_reminders();
select ok((select error like '%INVALID_RECURRENCE%' from public.job_runs where job = 'fire-reminders' order by id desc limit 1), 'bad RRULE logged in job_runs');
select ok((select fired_at is not null from public.reminders where message = 'bad rule'), 'and the reminder itself still fired');

-- chase waiting
:as_user
select public.capture('{"tasks":[{"title":"waiting on legal","status":"waiting"}]}'::jsonb, 'user');
:as_admin
update public.tasks set waiting_since = now() - interval '8 days' where title = 'waiting on legal';
select is(private.chase_waiting_tasks(), 1, 'waiting > 7 days gets a chase reminder');
select is(private.chase_waiting_tasks(), 0, 'not twice');

select * from finish();
rollback;
