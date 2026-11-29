-- 0016 — lifecycle jobs called by pg_cron (SPEC §4.8). The schedules themselves land in Phase 3 (§8.1).

create function private.refresh_hot_set(p_now timestamptz default now())
returns int
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_started timestamptz := clock_timestamp();
  v_n int := 0;
  v_c int;
begin
  with ranked as (
    select p.id, row_number() over (order by p.last_referenced_at desc) as rn
    from people p
    where p.archived_at is null and p.last_referenced_at >= p_now - interval '60 days'
  )
  update people p set is_hot = exists (select 1 from ranked r where r.id = p.id and r.rn <= 30)
  where p.is_hot is distinct from exists (select 1 from ranked r where r.id = p.id and r.rn <= 30);
  get diagnostics v_c = row_count; v_n := v_n + v_c;

  -- terms tied to a completed or cancelled project are demoted
  with ranked as (
    select g.id, row_number() over (order by g.last_referenced_at desc) as rn
    from glossary g
    left join projects pr on pr.id = g.ref_project_id
    where g.last_referenced_at >= p_now - interval '60 days'
      and (pr.id is null or pr.status not in ('completed', 'cancelled'))
  )
  update glossary g set is_hot = exists (select 1 from ranked r where r.id = g.id and r.rn <= 30)
  where g.is_hot is distinct from exists (select 1 from ranked r where r.id = g.id and r.rn <= 30);
  get diagnostics v_c = row_count; v_n := v_n + v_c;

  update projects set is_hot = (status = 'active') where is_hot is distinct from (status = 'active');
  get diagnostics v_c = row_count; v_n := v_n + v_c;

  insert into job_runs (job, started_at, finished_at, rows_affected)
  values ('nightly-hot-set', v_started, clock_timestamp(), v_n);
  return v_n;
end;
$$;

create function private.archive_closed_tasks(p_now timestamptz default now())
returns int
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_started timestamptz := clock_timestamp();
  v_n int;
begin
  update tasks set archived_at = p_now
  where status in ('done', 'cancelled') and archived_at is null
    and coalesce(completed_at, cancelled_at) < p_now - interval '7 days';
  get diagnostics v_n = row_count;
  insert into job_runs (job, started_at, finished_at, rows_affected)
  values ('nightly-archive', v_started, clock_timestamp(), v_n);
  return v_n;
end;
$$;

-- The only deletes in the system (ground rule 5): system logs.
create function private.purge_job_logs(p_now timestamptz default now())
returns int
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_started timestamptz := clock_timestamp();
  v_a int;
  v_b int;
begin
  delete from cron.job_run_details where start_time < p_now - interval '7 days';
  get diagnostics v_a = row_count;
  delete from job_runs where started_at < p_now - interval '90 days';
  get diagnostics v_b = row_count;
  insert into job_runs (job, started_at, finished_at, rows_affected)
  values ('purge-job-logs', v_started, clock_timestamp(), v_a + v_b);
  return v_a + v_b;
end;
$$;

revoke execute on function private.refresh_hot_set(timestamptz) from public, anon, authenticated, service_role;
revoke execute on function private.archive_closed_tasks(timestamptz) from public, anon, authenticated, service_role;
revoke execute on function private.purge_job_logs(timestamptz) from public, anon, authenticated, service_role;
