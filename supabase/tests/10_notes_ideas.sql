-- Notes and ideas (SPEC §4.5, §4.10)
begin;
select no_plan();
\ir _helpers.psql

:as_claude
select set_config('t.n', public.capture('{"notes":[{"kind":"note","title":"Pricing","body":"What we charge"}]}'::jsonb, 'claude') -> 'note_ids' ->> 0, true);
select set_config('t.task', public.capture('{"tasks":[{"title":"link target"}]}'::jsonb, 'claude') -> 'task_ids' ->> 0, true);

-- update_note: guard, force, kind rules, body rules
:as_chatgpt
select throws_ok($$ select public.update_note(current_setting('t.n')::uuid, '{"body":"edited"}'::jsonb, 'chatgpt') $$, 'P0001', 'RECENT_EDIT_CONFLICT', 'other actor within 5 min conflicts');
select lives_ok($$ select public.update_note(current_setting('t.n')::uuid, '{"body":"edited"}'::jsonb, 'chatgpt', true) $$, 'p_force bypasses');
select throws_ok($$ select public.update_note(current_setting('t.n')::uuid, '{"kind":"idea"}'::jsonb, 'chatgpt') $$, 'P0001', 'INVALID_KIND_CHANGE', 'kind cannot move to idea');
select throws_ok($$ select public.update_note(current_setting('t.n')::uuid, '{"body":"  "}'::jsonb, 'chatgpt') $$, 'P0001', 'NOTE_BODY_REQUIRED', 'empty body rejected');
select throws_ok($$ select public.update_note(current_setting('t.n')::uuid, '{"stage":"parked"}'::jsonb, 'chatgpt') $$, 'P0001', 'UNKNOWN_FIELD', 'stage cannot be patched');
select lives_ok($$ select public.update_note(current_setting('t.n')::uuid, '{"kind":"decision"}'::jsonb, 'chatgpt') $$, 'kind can change between non-idea kinds');

-- a body edit nulls embedding and moves updated_at
:as_admin
update public.notes set embedding = array_fill(0.1, array[512])::extensions.vector(512)::extensions.halfvec(512), updated_at = '2026-01-01'
where id = current_setting('t.n')::uuid;
:as_chatgpt
select public.update_note(current_setting('t.n')::uuid, '{"body":"What we charge, revised"}'::jsonb, 'chatgpt');
:as_admin
select ok((select embedding is null from public.notes where id = current_setting('t.n')::uuid), 'body edit nulls the embedding');
select ok((select updated_at > '2026-01-01' from public.notes where id = current_setting('t.n')::uuid), 'body edit moves updated_at');

-- links: link, unlink, relink → one live row
:as_chatgpt
select lives_ok($$ select public.link_note(current_setting('t.n')::uuid, 'task', current_setting('t.task')::uuid, 'chatgpt') $$, 'link note to task');
select lives_ok($$ select public.link_note(current_setting('t.n')::uuid, 'task', current_setting('t.task')::uuid, 'chatgpt') $$, 'link is idempotent');
select lives_ok($$ select public.unlink_note(current_setting('t.n')::uuid, 'task', current_setting('t.task')::uuid, 'chatgpt') $$, 'unlink');
select throws_ok($$ select public.unlink_note(current_setting('t.n')::uuid, 'task', current_setting('t.task')::uuid, 'chatgpt') $$, 'P0001', 'LINK_NOT_FOUND', 'unlink of a missing link raises');
select is(jsonb_array_length(public.get_note(current_setting('t.n')::uuid) -> 'links'), 0, 'get_note omits removed links');
select lives_ok($$ select public.link_note(current_setting('t.n')::uuid, 'task', current_setting('t.task')::uuid, 'chatgpt') $$, 'relink');
select is((select count(*)::int from public.note_links where note_id = current_setting('t.n')::uuid), 1, 'one row after unlink then link');
select is((select count(*)::int from public.note_links where note_id = current_setting('t.n')::uuid and removed_at is null), 1, 'and it is live');
select throws_ok($$ select public.link_note(current_setting('t.n')::uuid, 'person', gen_random_uuid(), 'chatgpt') $$, 'P0001', 'LINK_TARGET_NOT_FOUND', 'missing target raises');
:as_admin
insert into public.people (owner_id, full_name, nicknames) values (:'other_id', 'Not Mine', '{NM}');
:as_chatgpt
select throws_ok($$ select public.link_note(current_setting('t.n')::uuid, 'person', (select id from public.people where full_name = 'Not Mine'), 'chatgpt') $$,
                 'P0001', 'LINK_TARGET_NOT_FOUND', 'another owner''s row raises');
:as_admin
select set_config('t.notmine', (select id::text from public.people where full_name = 'Not Mine'), true);
:as_chatgpt
select throws_ok($$ select public.link_note(current_setting('t.n')::uuid, 'person', current_setting('t.notmine')::uuid, 'chatgpt') $$,
                 'P0001', 'LINK_TARGET_NOT_FOUND', 'another owner''s row raises (by id)');

-- archive / restore
select lives_ok($$ select public.archive_note(current_setting('t.n')::uuid, 'chatgpt') $$, 'archive');
select lives_ok($$ select public.archive_note(current_setting('t.n')::uuid, 'chatgpt') $$, 'archive is idempotent');
select is((select count(*)::int from public.notes where id = current_setting('t.n')::uuid), 1, 'archived note row still present');
select is((select count(*)::int from public.note_links where note_id = current_setting('t.n')::uuid and removed_at is null), 1, 'its links stay');
select is((select count(*)::int from public.hybrid_search('charge') where id = current_setting('t.n')::uuid), 0, 'archived note leaves hybrid_search');
select is((select count(*)::int from public.hybrid_search('charge', null, 10, true) where id = current_setting('t.n')::uuid), 1, 'unless archived rows are included');
select is((select count(*)::int from jsonb_array_elements(public.related('task', current_setting('t.task')::uuid) -> 'links') l where l ->> 'id' = current_setting('t.n')), 0, 'archived note leaves related');
select throws_ok($$ select public.update_note(current_setting('t.n')::uuid, '{"title":"x"}'::jsonb, 'chatgpt', true) $$, 'P0001', 'NOTE_ARCHIVED', 'archived note cannot be edited');
select is(jsonb_array_length(public.list_notes()), 0, 'list_notes hides archived notes');
select is(jsonb_array_length(public.list_notes(p_include_archived => true)), 1, 'unless asked');
select lives_ok($$ select public.restore_note(current_setting('t.n')::uuid, 'chatgpt') $$, 'restore');
select is((select count(*)::int from public.hybrid_search('charge') where id = current_setting('t.n')::uuid), 1, 'restored note is back in search');
select is((select count(*)::int from jsonb_array_elements(public.related('task', current_setting('t.task')::uuid) -> 'links') l where l ->> 'id' = current_setting('t.n')), 1, 'and in related');

-- ideas
:as_user
select set_config('t.i', public.capture('{"notes":[{"kind":"idea","title":"Self-serve onboarding","body":"What if customers onboarded themselves"}]}'::jsonb, 'user') -> 'note_ids' ->> 0, true);
select set_config('t.i2', public.capture('{"notes":[{"kind":"idea","title":"Second idea","body":"another"}]}'::jsonb, 'user') -> 'note_ids' ->> 0, true);
select set_config('t.i3', public.capture('{"notes":[{"kind":"idea","title":"Third idea","body":"yet another"}]}'::jsonb, 'user') -> 'note_ids' ->> 0, true);
select set_config('t.related', public.capture(jsonb_build_object('notes', jsonb_build_array(jsonb_build_object('body', 'research for onboarding',
  'links', jsonb_build_array(jsonb_build_object('target_type', 'note', 'target_id', current_setting('t.i')))))), 'user') -> 'note_ids' ->> 0, true);

select lives_ok($$ select public.set_idea_stage(current_setting('t.i')::uuid, 'parked', null, 'user') $$, 'seed → parked');
select is((select count(*)::int from public.reminders where note_id = current_setting('t.i')::uuid), 1, 'parking creates a revisit reminder');
select ok((select remind_at > now() + interval '13 days' from public.reminders where note_id = current_setting('t.i')::uuid), 'about 14 days out');
select throws_ok($$ select public.set_idea_stage(current_setting('t.i')::uuid, 'seed', null, 'user') $$, 'P0001', 'INVALID_STAGE_TRANSITION', 'parked → seed rejected');
select set_config('t.res', public.set_idea_stage(current_setting('t.i')::uuid, 'promoted', null, 'user')::text, true);
select ok((current_setting('t.res')::jsonb ->> 'promoted_project_id') is not null, 'promoted returns a project id');
select is((select name from public.projects where id = (current_setting('t.res')::jsonb ->> 'promoted_project_id')::uuid), 'Self-serve onboarding', 'project named from the idea title');
select is((select project_id::text from public.notes where id = current_setting('t.related')::uuid), current_setting('t.res')::jsonb ->> 'promoted_project_id', 'linked notes re-linked to the project');
select throws_ok($$ select public.set_idea_stage(current_setting('t.i')::uuid, 'exploring', null, 'user') $$, 'P0001', 'INVALID_STAGE_TRANSITION', 'promoted is final');
select lives_ok($$ select public.set_idea_stage(current_setting('t.i2')::uuid, 'promoted', null, 'user') $$, 'seed → promoted directly is allowed');
select throws_ok($$ select public.set_idea_stage(current_setting('t.i3')::uuid, 'dropped', '', 'user') $$, 'P0001', 'DROP_REASON_REQUIRED', 'dropped needs a reason');
select lives_ok($$ select public.set_idea_stage(current_setting('t.i3')::uuid, 'dropped', 'not worth it', 'user') $$, 'dropped with a reason');
select throws_ok($$ select public.set_idea_stage(current_setting('t.n')::uuid, 'parked', null, 'user') $$, 'P0001', 'NOT_AN_IDEA', 'only ideas have stages');

-- stale seeds
select set_config('t.old', public.capture('{"notes":[{"kind":"idea","body":"old seed"}]}'::jsonb, 'user') -> 'note_ids' ->> 0, true);
:as_admin
update public.notes set captured_at = now() - interval '45 days' where id = current_setting('t.old')::uuid;
:as_user
select is(jsonb_array_length(public.stale_seeds()), 1, 'one stale seed');

select * from finish();
rollback;
