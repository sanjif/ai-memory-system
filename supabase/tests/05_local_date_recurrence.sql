-- Local date and recurrence across DST (SPEC §4, §4.7, §4.10)
begin;
select no_plan();
\ir _helpers.psql

:as_user
select public.set_preferences('{"timezone":"America/New_York"}'::jsonb, 'user');
select public.capture('{"tasks":[{"title":"due Dec 1","due_date":"2026-12-01"}]}'::jsonb, 'user');

-- 2026-12-02 01:30 UTC is 20:30 on 1 December in New York: the task is due today, not overdue.
select is(private.local_today('2026-12-02 01:30+00'), '2026-12-01'::date, 'local_today is the New York date');
select is(jsonb_array_length(public.hot_cache('2026-12-02 01:30+00') -> 'overdue_tasks'), 0, 'not overdue at 8:30 pm New York');
select is(jsonb_array_length(public.hot_cache('2026-12-02 01:30+00') -> 'due_this_week'), 1, 'due this week instead');
select is(jsonb_array_length(public.hot_cache('2026-12-02 05:30+00') -> 'overdue_tasks'), 1, 'overdue after local midnight');
select is((public.my_plate('2026-12-02 05:30+00') -> 0 ->> 'group'), 'overdue', 'my_plate puts it in overdue after local midnight');

:as_admin
-- weekly 09:00 New York on 2027-03-08 → 09:00 New York on 2027-03-15, across the 2027-03-14 clock change
select is(private.next_occurrence('2027-03-08 09:00 America/New_York', 'FREQ=WEEKLY', 'America/New_York'),
          '2027-03-15 09:00 America/New_York'::timestamptz, 'weekly reminder keeps 09:00 local across DST');
select is(private.next_occurrence('2027-03-13 09:00 America/New_York', 'FREQ=DAILY', 'America/New_York'),
          '2027-03-14 09:00 America/New_York'::timestamptz, 'daily reminder keeps 09:00 local on the DST day');
select is(private.next_occurrence('2027-01-31 09:00 America/New_York', 'FREQ=MONTHLY', 'America/New_York'),
          '2027-02-28 09:00 America/New_York'::timestamptz, 'monthly clamps to the end of a short month');
-- 2027-03-08 is a Monday
select is(private.next_occurrence('2027-03-08 09:00 America/New_York', 'FREQ=WEEKLY;BYDAY=MO,TH', 'America/New_York'),
          '2027-03-11 09:00 America/New_York'::timestamptz, 'BYDAY picks the next day in the week');
select is(private.next_occurrence('2027-03-11 09:00 America/New_York', 'FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH', 'America/New_York'),
          '2027-03-22 09:00 America/New_York'::timestamptz, 'BYDAY with INTERVAL=2 skips a week');
select throws_ok($$ select private.parse_rrule('FREQ=HOURLY') $$, 'P0001', 'INVALID_RECURRENCE', 'FREQ=HOURLY rejected');
select throws_ok($$ select private.parse_rrule('FREQ=MONTHLY;BYDAY=MO') $$, 'P0001', 'INVALID_RECURRENCE', 'MONTHLY with BYDAY rejected');
select throws_ok($$ select private.parse_rrule('FREQ=DAILY;COUNT=3') $$, 'P0001', 'INVALID_RECURRENCE', 'unsupported part rejected');

select * from finish();
rollback;
