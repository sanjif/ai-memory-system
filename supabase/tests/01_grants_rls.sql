-- Grants and RLS (SPEC §4.10): anon reads nothing; authenticated cannot write directly; owner reads own rows.
begin;
select no_plan();
\ir _helpers.psql

:as_user
select public.capture('{"notes":[{"body":"grant test note"}],"tasks":[{"title":"grant test task"}]}'::jsonb, 'user');
select public.upsert_person('{"full_name":"Grant Person","nicknames":["GP"]}'::jsonb, 'user');
:as_admin

-- anon: no table readable
select ok(not has_table_privilege('anon', format('public.%I', c.relname), 'select'), 'anon cannot select ' || c.relname)
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relkind = 'r';

-- authenticated: no insert/update/delete anywhere; select on user tables only
select ok(not has_table_privilege('authenticated', format('public.%I', c.relname), 'insert')
          and not has_table_privilege('authenticated', format('public.%I', c.relname), 'update')
          and not has_table_privilege('authenticated', format('public.%I', c.relname), 'delete'),
          'authenticated has no write privilege on ' || c.relname)
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relkind = 'r';

select ok(not has_table_privilege('authenticated', 'public.app_settings', 'select'), 'app_settings not readable');
select ok(not has_table_privilege('authenticated', 'public.job_runs', 'select'), 'job_runs not readable');

select ok(c.relrowsecurity, 'RLS enabled on ' || c.relname)
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relkind = 'r';

-- direct writes as authenticated are denied
:as_user
select throws_ok($$ insert into public.tasks (title) values ('direct') $$, '42501', null, 'direct insert denied');
select throws_ok($$ update public.tasks set title = 'x' $$, '42501', null, 'direct update denied');
select throws_ok($$ delete from public.notes $$, '42501', null, 'direct delete denied');
select throws_ok($$ insert into public.oauth_clients (client_id, actor) values ('x', 'claude') $$, '42501', null, 'direct oauth_clients insert denied');

-- the owner reads their rows; rows of another owner are invisible
select is((select count(*)::int from public.tasks), 1, 'owner sees own task');
select is((select count(*)::int from public.people), 1, 'owner sees own person');
:as_admin
insert into public.tasks (owner_id, title) values (:'other_id', 'someone else''s task');
:as_user
select is((select count(*)::int from public.tasks), 1, 'another owner''s row is not visible');

-- anon sees zero rows and cannot call functions
:as_anon
select throws_ok($$ select count(*) from public.tasks $$, '42501', null, 'anon cannot read tasks');
select throws_ok($$ select public.my_plate() $$, '42501', null, 'anon cannot call my_plate');

select * from finish();
rollback;
