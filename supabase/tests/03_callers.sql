-- Caller checks (SPEC §4, §4.10)
begin;
select no_plan();
\ir _helpers.psql

:as_user
select set_config('t.task', public.capture('{"tasks":[{"title":"caller test"}]}'::jsonb, 'user') -> 'task_ids' ->> 0, true);

:as_unmapped
select throws_ok($$ select public.my_plate() $$, 'P0001', 'UNKNOWN_CLIENT', 'unmapped client: read raises UNKNOWN_CLIENT');
select throws_ok($$ select public.complete_task(current_setting('t.task')::uuid, 'claude') $$, 'P0001', 'UNKNOWN_CLIENT', 'unmapped client: write raises UNKNOWN_CLIENT');
select is((select count(*)::int from public.tasks), 0, 'unmapped client selects zero tasks');
select is((select count(*)::int from public.oauth_clients), 0, 'unmapped client selects zero oauth_clients');

:as_unmapped
select throws_ok($$ select public.whoami() $$, 'P0001', 'UNKNOWN_CLIENT', 'whoami: unmapped client');
:as_revoked
select throws_ok($$ select public.whoami() $$, 'P0001', 'CLIENT_REVOKED', 'whoami: revoked client');
select throws_ok($$ select public.hot_cache() $$, 'P0001', 'CLIENT_REVOKED', 'revoked client raises CLIENT_REVOKED');
select is((select count(*)::int from public.tasks), 0, 'revoked client selects zero tasks');

:as_claude
select is(public.whoami() ->> 'actor', 'claude', 'whoami: mapped client reports its actor');
select throws_ok($$ select public.complete_task(current_setting('t.task')::uuid, 'chatgpt') $$, 'P0001', 'ACTOR_MISMATCH', 'claude passing chatgpt raises ACTOR_MISMATCH');
select throws_ok($$ select public.complete_task(current_setting('t.task')::uuid, 'user') $$, 'P0001', 'ACTOR_MISMATCH', 'a client cannot write as user');
select throws_ok($$ select public.map_oauth_client('x', 'claude', null) $$, 'P0001', 'SIGN_IN_APP_ONLY', 'map_oauth_client refused with a client_id');
select throws_ok($$ select public.revoke_oauth_client('chatgpt-test') $$, 'P0001', 'SIGN_IN_APP_ONLY', 'revoke_oauth_client refused with a client_id');
select is((select count(*)::int from public.tasks), 1, 'mapped client reads the owner''s rows');
select lives_ok($$ select public.complete_task(current_setting('t.task')::uuid, 'claude', true) $$, 'mapped client writes as its own actor');
select is((select updated_by from public.tasks where id = current_setting('t.task')::uuid), 'claude', 'updated_by records the client''s actor');

:as_user
select is(public.whoami() ->> 'actor', 'user', 'whoami: sign-in app session is user');
select throws_ok($$ select public.capture('{"tasks":[{"title":"x"}]}'::jsonb, 'claude') $$, 'P0001', 'ACTOR_MISMATCH', 'the sign-in app session must pass user');
select lives_ok($$ select public.map_oauth_client('new-client', 'chatgpt', 'New') $$, 'sign-in app maps a client');
select is((select actor from public.oauth_clients where client_id = 'new-client'), 'chatgpt', 'mapped as chatgpt');
select throws_ok($$ select public.map_oauth_client('new-client2', 'gemini', null) $$, 'P0001', 'INVALID_ACTOR', 'unknown actor rejected');
select lives_ok($$ select public.revoke_oauth_client('new-client') $$, 'sign-in app revokes a client');
select throws_ok($$ select public.map_oauth_client('new-client', 'chatgpt', null) $$, 'P0001', 'CLIENT_REVOKED', 'a revoked client cannot be remapped');
select throws_ok($$ select public.revoke_oauth_client('missing') $$, 'P0001', 'UNKNOWN_CLIENT', 'revoking an unknown client raises');

select * from finish();
rollback;
