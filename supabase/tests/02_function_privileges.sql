-- Function privileges (SPEC §4.10): anon and service_role execute nothing in public/private/util;
-- authenticated executes exactly the allow-list. A new function fails here until it is added on purpose.
begin;
select no_plan();

create temp table allow_list (fn text primary key) on commit drop;
insert into allow_list values
  -- §4 functions an assistant, the dashboard or the sign-in app calls
  ('public.whoami'), ('public.decode'), ('public.hot_cache'), ('public.get_preferences'), ('public.set_preferences'),
  ('public.map_oauth_client'), ('public.revoke_oauth_client'),
  ('public.capture'),
  ('public.complete_task'), ('public.cancel_task'), ('public.set_task_status'), ('public.update_task'),
  ('public.my_plate'), ('public.stale_tasks'), ('public.diff_external_tasks'),
  ('public.upsert_person'), ('public.merge_people'), ('public.upsert_project'), ('public.close_project'),
  ('public.upsert_glossary'),
  ('public.set_idea_stage'), ('public.update_note'), ('public.archive_note'), ('public.restore_note'),
  ('public.link_note'), ('public.unlink_note'), ('public.stale_seeds'),
  ('public.semantic_search'), ('public.hybrid_search'), ('public.related'),
  ('public.add_agenda_item'), ('public.agenda_for'), ('public.close_agenda_items'), ('public.drop_agenda_item'),
  ('public.stale_agenda_items'),
  ('public.snooze_reminder'), ('public.dismiss_reminder'), ('public.update_reminder'), ('public.due_reminders'),
  ('public.export_tasks_md'), ('public.export_hot_md'),
  ('public.list_tasks'), ('public.list_notes'), ('public.get_note'), ('public.list_people'),
  ('public.list_projects'), ('public.list_glossary'), ('public.list_reminders'),
  -- the four helpers that policies and read-only functions call (§3)
  ('private.caller_allowed'), ('private.assert_caller'), ('private.local_today'), ('private.app_setting');

create temp view our_functions as
  select p.oid, n.nspname || '.' || p.proname as fn, p.oid::regprocedure::text as sig
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname in ('public', 'private', 'util')
    and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e');

select ok(not has_function_privilege('anon', oid, 'execute'), 'anon cannot execute ' || sig) from our_functions;
select ok(not has_function_privilege('service_role', oid, 'execute'), 'service_role cannot execute ' || sig) from our_functions;
select ok(not exists (select 1 from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
                    where p.oid = o.oid and a.grantee = 0 and a.privilege_type = 'EXECUTE'),
          'PUBLIC cannot execute ' || o.sig)
from our_functions o;

select is(has_function_privilege('authenticated', oid, 'execute'),
          fn in (select fn from allow_list),
          'authenticated execute on ' || sig || ' matches the allow-list')
from our_functions;

select is((select count(*)::int from allow_list a where not exists (select 1 from our_functions o where o.fn = a.fn)), 0,
          'every allow-listed function exists');

select * from finish();
rollback;
