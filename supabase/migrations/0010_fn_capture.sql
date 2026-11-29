-- 0010 — recurrence helpers and capture (SPEC §4.2, §4.7)

-- Parses the RRULE subset this system supports: FREQ=DAILY|WEEKLY|MONTHLY, INTERVAL=n, BYDAY (WEEKLY only).
-- Anything else raises INVALID_RECURRENCE.
create function private.parse_rrule(p_rrule text)
returns jsonb
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_rule   text := upper(btrim(p_rrule));
  v_part   text;
  v_key    text;
  v_val    text;
  v_freq   text;
  v_int    int := 1;
  v_days   int[] := '{}';
  v_day    text;
begin
  if v_rule is null or v_rule = '' then
    raise exception using message = 'INVALID_RECURRENCE', errcode = 'P0001', detail = coalesce(p_rrule, 'null');
  end if;
  if v_rule like 'RRULE:%' then
    v_rule := substr(v_rule, 7);
  end if;

  foreach v_part in array string_to_array(v_rule, ';') loop
    continue when v_part = '';
    v_key := split_part(v_part, '=', 1);
    v_val := split_part(v_part, '=', 2);
    if v_key = 'FREQ' then
      if v_val not in ('DAILY', 'WEEKLY', 'MONTHLY') then
        raise exception using message = 'INVALID_RECURRENCE', errcode = 'P0001', detail = p_rrule;
      end if;
      v_freq := v_val;
    elsif v_key = 'INTERVAL' then
      if v_val !~ '^[1-9][0-9]{0,2}$' then
        raise exception using message = 'INVALID_RECURRENCE', errcode = 'P0001', detail = p_rrule;
      end if;
      v_int := v_val::int;
    elsif v_key = 'BYDAY' then
      foreach v_day in array string_to_array(v_val, ',') loop
        v_days := v_days || case v_day
          when 'MO' then 1 when 'TU' then 2 when 'WE' then 3 when 'TH' then 4
          when 'FR' then 5 when 'SA' then 6 when 'SU' then 7 else null end;
        if v_days[cardinality(v_days)] is null then
          raise exception using message = 'INVALID_RECURRENCE', errcode = 'P0001', detail = p_rrule;
        end if;
      end loop;
    else
      raise exception using message = 'INVALID_RECURRENCE', errcode = 'P0001', detail = p_rrule;
    end if;
  end loop;

  if v_freq is null or (cardinality(v_days) > 0 and v_freq <> 'WEEKLY') then
    raise exception using message = 'INVALID_RECURRENCE', errcode = 'P0001', detail = p_rrule;
  end if;

  return jsonb_build_object('freq', v_freq, 'interval', v_int,
    'byday', (select coalesce(jsonb_agg(d order by d), '[]'::jsonb) from (select distinct unnest(v_days) d) x));
end;
$$;

-- The next occurrence after p_at, stepped on the owner's local clock so 09:00 stays 09:00 across DST.
create function private.next_occurrence(p_at timestamptz, p_rrule text, p_tz text)
returns timestamptz
language plpgsql
stable
set search_path = ''
as $$
declare
  v_rule  jsonb := private.parse_rrule(p_rrule);
  v_local timestamp := p_at at time zone p_tz;
  v_int   int := (v_rule ->> 'interval')::int;
  v_cur   int;
  v_next  int;
  v_first int;
begin
  case v_rule ->> 'freq'
    when 'DAILY' then
      v_local := v_local + make_interval(days => v_int);
    when 'MONTHLY' then
      v_local := v_local + make_interval(months => v_int);
    when 'WEEKLY' then
      if jsonb_array_length(v_rule -> 'byday') = 0 then
        v_local := v_local + make_interval(days => 7 * v_int);
      else
        v_cur := extract(isodow from v_local)::int;
        select min(d::int) into v_next from jsonb_array_elements_text(v_rule -> 'byday') d where d::int > v_cur;
        if v_next is not null then
          v_local := v_local + make_interval(days => v_next - v_cur);
        else
          select min(d::int) into v_first from jsonb_array_elements_text(v_rule -> 'byday') d;
          v_local := v_local + make_interval(days => 7 * v_int - v_cur + v_first);
        end if;
      end if;
  end case;
  return v_local at time zone p_tz;
end;
$$;

revoke execute on function private.parse_rrule(text) from public, anon, authenticated, service_role;
revoke execute on function private.next_occurrence(timestamptz, text, text) from public, anon, authenticated, service_role;

-- ── capture ──────────────────────────────────────────────────────────────────

create function public.capture(p_payload jsonb, p_actor text default 'user')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid       uuid := auth.uid();
  v_source    capture_source;
  v_notes     jsonb := '{}'::jsonb;   -- tmp_id → id
  v_tasks     jsonb := '{}'::jsonb;
  v_note_ids  uuid[] := '{}';
  v_task_ids  uuid[] := '{}';
  v_agenda_ids uuid[] := '{}';
  v_rem_ids   uuid[] := '{}';
  v_item      jsonb;
  v_link      jsonb;
  v_id        uuid;
  v_kind      note_kind;
  v_stage     idea_stage;
  v_status    task_status;
  v_note_ref  uuid;
  v_task_ref  uuid;
begin
  perform private.assert_caller(p_actor);
  if p_payload is null or jsonb_typeof(p_payload) <> 'object' then
    perform private.raise_contract('INVALID_PAYLOAD');
  end if;
  perform private.assert_patch_keys(p_payload, array['source','confirmed','notes','tasks','agenda_items','reminders'], 'INVALID_PAYLOAD');

  begin
    v_source := coalesce(p_payload ->> 'source', 'self')::capture_source;
  exception when invalid_text_representation then
    perform private.raise_contract('INVALID_PAYLOAD', jsonb_build_object('source', p_payload ->> 'source'));
  end;
  if v_source = 'tracker' then
    perform private.raise_contract('INVALID_PAYLOAD', jsonb_build_object('source', 'tracker'));
  end if;
  -- P0-7: anything not self-dictated is written only after the user confirmed it.
  if v_source <> 'self' and (p_payload -> 'confirmed') is distinct from 'true'::jsonb then
    perform private.raise_contract('CAPTURE_UNCONFIRMED');
  end if;

  -- notes
  for v_item in select * from jsonb_array_elements(coalesce(p_payload -> 'notes', '[]'::jsonb)) loop
    if coalesce(btrim(v_item ->> 'body'), '') = '' then
      perform private.raise_contract('NOTE_BODY_REQUIRED', jsonb_build_object('tmp_id', v_item ->> 'tmp_id'));
    end if;
    v_kind  := coalesce(v_item ->> 'kind', 'note')::note_kind;
    v_stage := case when v_kind = 'idea' then coalesce(v_item ->> 'stage', 'seed')::idea_stage end;
    if v_stage in ('promoted', 'dropped') then
      perform private.raise_contract('INVALID_STAGE_TRANSITION', jsonb_build_object('stage', v_stage));
    end if;
    perform private.assert_owned('project', (v_item ->> 'project_id')::uuid);

    insert into notes (kind, title, body, stage, project_id, source, updated_by)
    values (v_kind, v_item ->> 'title', v_item ->> 'body', v_stage, (v_item ->> 'project_id')::uuid, v_source, p_actor)
    returning id into v_id;
    v_note_ids := v_note_ids || v_id;
    if v_item ? 'tmp_id' then
      v_notes := v_notes || jsonb_build_object(v_item ->> 'tmp_id', v_id);
    end if;

    for v_link in select * from jsonb_array_elements(coalesce(v_item -> 'links', '[]'::jsonb)) loop
      perform private.assert_owned(v_link ->> 'target_type', (v_link ->> 'target_id')::uuid, 'LINK_TARGET_NOT_FOUND');
      insert into note_links (note_id, target_type, target_id, updated_by)
      values (v_id, (v_link ->> 'target_type')::link_target, (v_link ->> 'target_id')::uuid, p_actor)
      on conflict do nothing;
    end loop;
  end loop;

  -- tasks
  for v_item in select * from jsonb_array_elements(coalesce(p_payload -> 'tasks', '[]'::jsonb)) loop
    if coalesce(btrim(v_item ->> 'title'), '') = '' then
      perform private.raise_contract('TASK_TITLE_REQUIRED', jsonb_build_object('tmp_id', v_item ->> 'tmp_id'));
    end if;
    v_status := coalesce(v_item ->> 'status', 'active')::task_status;
    if v_status in ('done', 'cancelled') then
      perform private.raise_contract('INVALID_TASK_STATUS', jsonb_build_object('status', v_status));
    end if;
    perform private.assert_owned('person',  (v_item ->> 'for_person_id')::uuid);
    perform private.assert_owned('project', (v_item ->> 'project_id')::uuid);
    v_note_ref := null;
    if v_item ? 'note_tmp_id' and v_item ->> 'note_tmp_id' is not null then
      v_note_ref := (v_notes ->> (v_item ->> 'note_tmp_id'))::uuid;
      if v_note_ref is null then
        perform private.raise_contract('UNKNOWN_TMP_ID', jsonb_build_object('note_tmp_id', v_item ->> 'note_tmp_id'));
      end if;
    end if;

    insert into tasks (title, context, status, for_person_id, project_id, due_date, waiting_since, source, updated_by)
    values (v_item ->> 'title', v_item ->> 'context', v_status, (v_item ->> 'for_person_id')::uuid,
            (v_item ->> 'project_id')::uuid, (v_item ->> 'due_date')::date,
            case when v_status = 'waiting' then now() end, v_source, p_actor)
    returning id into v_id;
    v_task_ids := v_task_ids || v_id;
    if v_item ? 'tmp_id' then
      v_tasks := v_tasks || jsonb_build_object(v_item ->> 'tmp_id', v_id);
    end if;
    if v_note_ref is not null then
      insert into note_links (note_id, target_type, target_id, updated_by)
      values (v_note_ref, 'task', v_id, p_actor) on conflict do nothing;
    end if;
  end loop;

  -- agenda items
  for v_item in select * from jsonb_array_elements(coalesce(p_payload -> 'agenda_items', '[]'::jsonb)) loop
    if v_item ->> 'person_id' is null then
      perform private.raise_contract('PERSON_REQUIRED');
    end if;
    perform private.assert_owned('person', (v_item ->> 'person_id')::uuid);
    if coalesce(btrim(v_item ->> 'body'), '') = '' then
      perform private.raise_contract('AGENDA_BODY_REQUIRED');
    end if;
    v_note_ref := (v_notes ->> (v_item ->> 'note_tmp_id'))::uuid;
    v_task_ref := (v_tasks ->> (v_item ->> 'task_tmp_id'))::uuid;
    if (v_item ->> 'note_tmp_id' is not null and v_note_ref is null)
       or (v_item ->> 'task_tmp_id' is not null and v_task_ref is null) then
      perform private.raise_contract('UNKNOWN_TMP_ID');
    end if;
    insert into agenda_items (person_id, body, source_note_id, source_task_id, updated_by)
    values ((v_item ->> 'person_id')::uuid, v_item ->> 'body', v_note_ref, v_task_ref, p_actor)
    returning id into v_id;
    v_agenda_ids := v_agenda_ids || v_id;
  end loop;

  -- reminders
  for v_item in select * from jsonb_array_elements(coalesce(p_payload -> 'reminders', '[]'::jsonb)) loop
    if v_item ->> 'remind_at' is null then
      perform private.raise_contract('INVALID_REMINDER', jsonb_build_object('missing', 'remind_at'));
    end if;
    if coalesce(btrim(v_item ->> 'message'), '') = '' then
      perform private.raise_contract('REMINDER_MESSAGE_REQUIRED');
    end if;
    if v_item ->> 'recurrence' is not null then
      perform private.parse_rrule(v_item ->> 'recurrence');
    end if;
    v_note_ref := (v_notes ->> (v_item ->> 'note_tmp_id'))::uuid;
    v_task_ref := (v_tasks ->> (v_item ->> 'task_tmp_id'))::uuid;
    if (v_item ->> 'note_tmp_id' is not null and v_note_ref is null)
       or (v_item ->> 'task_tmp_id' is not null and v_task_ref is null) then
      perform private.raise_contract('UNKNOWN_TMP_ID');
    end if;
    insert into reminders (remind_at, message, task_id, note_id, recurrence, updated_by)
    values ((v_item ->> 'remind_at')::timestamptz, v_item ->> 'message', v_task_ref, v_note_ref,
            v_item ->> 'recurrence', p_actor)
    returning id into v_id;
    v_rem_ids := v_rem_ids || v_id;
  end loop;

  return jsonb_build_object(
    'note_ids', to_jsonb(v_note_ids), 'task_ids', to_jsonb(v_task_ids),
    'agenda_item_ids', to_jsonb(v_agenda_ids), 'reminder_ids', to_jsonb(v_rem_ids));
end;
$$;

revoke execute on function public.capture(jsonb, text) from public, anon, authenticated, service_role;
grant  execute on function public.capture(jsonb, text) to authenticated;
