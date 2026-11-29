-- set_preferences (SPEC §4.1, §4.10)
begin;
select no_plan();
\ir _helpers.psql

:as_user
select is(public.get_preferences() ->> 'timezone', 'America/New_York', 'defaults with no row');
select throws_ok($$ select public.set_preferences('{"timezone":"Mars/Base"}'::jsonb, 'user') $$, 'P0001', 'INVALID_TIMEZONE', 'unknown zone rejected');
select throws_ok($$ select public.set_preferences('{"reminder_offers_declined":0}'::jsonb, 'user') $$, 'P0001', 'UNKNOWN_PREFERENCE', 'reminder_offers_declined is not settable');
select is((select count(*)::int from public.preferences), 0, 'no row yet');
select lives_ok($$ select public.set_preferences('{"me":"Sanji"}'::jsonb, 'user') $$, 'creates the row');
select is((select count(*)::int from public.preferences), 1, 'one row');
select is(private.local_today('2026-12-02 01:30+00'), '2026-12-01'::date, 'New York date');
select public.set_preferences('{"timezone":"Europe/London"}'::jsonb, 'user');
select is(private.local_today('2026-12-02 01:30+00'), '2026-12-02'::date, 'London date after the change');
select is((select me from public.preferences), 'Sanji', 'other keys untouched');

:as_admin
update public.preferences set offer_reminders = false, reminder_offers_declined = 3;
:as_claude
select is((public.set_preferences('{"offer_reminders":true}'::jsonb, 'claude') ->> 'reminder_offers_declined')::int, 0, 'turning offers back on resets the declined count');
select is((select updated_by from public.preferences), 'claude', 'updated_by recorded');
select throws_ok($$ select public.set_preferences('{"items":"not an array"}'::jsonb, 'claude') $$, 'P0001', 'INVALID_PREFERENCE', 'items must be an array');

select * from finish();
rollback;
