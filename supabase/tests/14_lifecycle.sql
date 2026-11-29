-- Lifecycle jobs (SPEC §4.8, §4.10)
begin;
select no_plan();
\ir _helpers.psql

:as_admin
insert into public.people (owner_id, full_name, nicknames, last_referenced_at, is_hot)
  select :'owner_id', 'Hot ' || i, array['h' || i], now() - make_interval(hours => i), false from generate_series(1, 40) i;
insert into public.people (owner_id, full_name, nicknames, last_referenced_at, is_hot)
  values (:'owner_id', 'Stale One', '{stale}', now() - interval '90 days', true);
select private.refresh_hot_set();
select is((select count(*)::int from public.people where is_hot), 30, 'exactly 30 hot people when 41 exist');
select ok((select not is_hot from public.people where full_name = 'Stale One'), 'stale person demoted');
select ok((select is_hot from public.people where full_name = 'Hot 1'), 'most recent is hot');
select ok((select not is_hot from public.people where full_name = 'Hot 40'), 'the 40th is not');

insert into public.projects (owner_id, name, status, close_reason) values (:'owner_id', 'Closed P', 'completed', 'done');
insert into public.glossary (owner_id, term, kind, meaning, last_referenced_at, ref_project_id)
  values (:'owner_id', 'CP', 'acronym', 'closed project term', now(), (select id from public.projects where name = 'Closed P'));
select private.refresh_hot_set();
select ok((select not is_hot from public.glossary where term = 'CP'), 'term on a completed project demoted');
select ok((select not is_hot from public.projects where name = 'Closed P'), 'closed project not hot');

insert into public.tasks (owner_id, title, status, completed_at) values (:'owner_id', 'old done', 'done', now() - interval '8 days');
insert into public.tasks (owner_id, title, status, completed_at) values (:'owner_id', 'new done', 'done', now() - interval '2 days');
select private.archive_closed_tasks();
select ok((select archived_at is not null from public.tasks where title = 'old done'), '8-day-old done task archived');
select ok((select archived_at is null from public.tasks where title = 'new done'), '2-day-old done task not archived');
select is((select count(*)::int from public.tasks where title = 'old done'), 1, 'row still present');

-- purge: only system logs
create temp table counts_before as
  select relname, n_live_tup from pg_stat_user_tables where schemaname = 'public';
create temp table user_counts_before as
  select 'people' t, count(*) c from public.people union all select 'tasks', count(*) from public.tasks
  union all select 'notes', count(*) from public.notes union all select 'reminders', count(*) from public.reminders
  union all select 'projects', count(*) from public.projects union all select 'glossary', count(*) from public.glossary;
insert into cron.job_run_details (jobid, runid, job_pid, database, username, command, status, return_message, start_time, end_time)
  values (1, 999001, 1, 'postgres', 'postgres', 'select 1', 'succeeded', '', now() - interval '8 days', now() - interval '8 days');
insert into public.job_runs (job, started_at) values ('old', now() - interval '91 days');
insert into public.job_runs (job, started_at) values ('recent', now() - interval '1 day');
select private.purge_job_logs();
select is((select count(*)::int from cron.job_run_details where runid = 999001), 0, '8-day-old cron log row purged');
select is((select count(*)::int from public.job_runs where job = 'old'), 0, '91-day-old job_runs row purged');
select is((select count(*)::int from public.job_runs where job = 'recent'), 1, 'recent job_runs row kept');
select is((select count(*)::int from (
  select 'people' t, count(*) c from public.people union all select 'tasks', count(*) from public.tasks
  union all select 'notes', count(*) from public.notes union all select 'reminders', count(*) from public.reminders
  union all select 'projects', count(*) from public.projects union all select 'glossary', count(*) from public.glossary
  except select * from user_counts_before) x), 0, 'user table row counts unchanged');

select * from finish();
rollback;
