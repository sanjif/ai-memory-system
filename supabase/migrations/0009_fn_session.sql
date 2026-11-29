-- 0009 — decode, hot cache, preferences, OAuth client mapping (SPEC §4, §4.1)

-- ── private helpers used by write functions ──────────────────────────────────

-- Raises <p_code> unless the row exists and belongs to the caller. Static case: no dynamic SQL.
create function private.assert_owned(p_type text, p_id uuid, p_code text default 'REFERENCE_NOT_FOUND')
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_ok boolean;
begin
  if p_id is null then
    return;
  end if;
  v_ok := case p_type
    when 'person'  then exists (select 1 from public.people   where id = p_id and owner_id = auth.uid())
    when 'project' then exists (select 1 from public.projects where id = p_id and owner_id = auth.uid())
    when 'task'    then exists (select 1 from public.tasks    where id = p_id and owner_id = auth.uid())
    when 'note'    then exists (select 1 from public.notes    where id = p_id and owner_id = auth.uid())
    when 'agenda_item' then exists (select 1 from public.agenda_items where id = p_id and owner_id = auth.uid())
    else null
  end;
  if v_ok is null then
    raise exception using message = 'UNKNOWN_REFERENCE_TYPE', errcode = 'P0001', detail = p_type;
  end if;
  if not v_ok then
    raise exception using message = p_code, errcode = 'P0001',
      detail = jsonb_build_object('type', p_type, 'id', p_id)::text;
  end if;
end;
$$;

-- Raises UNKNOWN_FIELD when p_patch has a key outside p_allowed.
create function private.assert_patch_keys(p_patch jsonb, p_allowed text[], p_code text default 'UNKNOWN_FIELD')
returns void
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_bad text[];
begin
  if p_patch is null or jsonb_typeof(p_patch) <> 'object' then
    raise exception using message = 'INVALID_PATCH', errcode = 'P0001';
  end if;
  select array_agg(k) into v_bad from jsonb_object_keys(p_patch) k where k <> all (p_allowed);
  if v_bad is not null then
    raise exception using message = p_code, errcode = 'P0001', detail = to_jsonb(v_bad)::text;
  end if;
end;
$$;

revoke execute on function private.assert_owned(text, uuid, text) from public, anon, authenticated, service_role;
revoke execute on function private.assert_patch_keys(jsonb, text[], text) from public, anon, authenticated, service_role;

-- Lower-cased copy of a text array, for case-insensitive exact matches on nicknames and aliases.
create function private.lower_array(p text[])
returns text[]
language sql
immutable
parallel safe
set search_path = ''
as $$ select array(select lower(x) from unnest(p) x) $$;
revoke execute on function private.lower_array(text[]) from public, anon, authenticated, service_role;

-- Union of two text arrays, case-insensitive, keeping first-seen order (existing values first).
create function private.merge_arrays(p_a text[], p_b text[])
returns text[]
language sql
immutable
set search_path = ''
as $$
  select coalesce(array_agg(x order by o), '{}') from (
    select distinct on (lower(x)) x, o
    from unnest(coalesce(p_a, '{}') || coalesce(p_b, '{}')) with ordinality u(x, o)
    where btrim(x) <> ''
    order by lower(x), o
  ) d
$$;
revoke execute on function private.merge_arrays(text[], text[]) from public, anon, authenticated, service_role;

create index people_nicknames_lower_gin on public.people using gin (private.lower_array(nicknames));
create index people_full_name_lower_idx on public.people (lower(full_name));
create index projects_aliases_lower_gin on public.projects using gin (private.lower_array(aliases));

-- ── decode ───────────────────────────────────────────────────────────────────

create function public.decode(p_tokens text[], p_actor text default 'user')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
  v_result jsonb;
  v_hits jsonb;
begin
  perform private.assert_caller(p_actor);

  with toks as (
    select t as token, lower(t) as ltok, o::int as ord from unnest(p_tokens) with ordinality u(t, o)
    where t is not null and btrim(t) <> ''
  ),
  -- One lateral lookup per token and source, so each one is an index probe.
  cands as (
    select k.ord, k.token, c.*
    from toks k
    cross join lateral (
      (select 'person'::text as type, p.id, p.full_name as display, 'exact'::text as confidence, 1::real as sim, 1 as pri
       from people p where p.owner_id = v_uid and p.archived_at is null and lower(p.full_name) = k.ltok limit 1)
      union all
      (select 'person', p.id, p.full_name, 'exact', 1, 1
       from people p where p.owner_id = v_uid and p.archived_at is null
         and private.lower_array(p.nicknames) @> array[k.ltok] limit 1)
      union all
      (select 'project', pr.id, pr.name, 'exact', 1, 2
       from projects pr where pr.owner_id = v_uid and lower(pr.name) = k.ltok limit 1)
      union all
      (select 'project', pr.id, pr.name, 'exact', 1, 2
       from projects pr where pr.owner_id = v_uid and private.lower_array(pr.aliases) @> array[k.ltok] limit 1)
      union all
      (select 'glossary', g.id, g.term || ' — ' || g.meaning, 'exact', 1, 3
       from glossary g where g.owner_id = v_uid and lower(g.term) = k.ltok limit 1)
      -- trigram: nearest neighbour by <-> on the GiST index; kept only when similarity > 0.6
      union all
      (select 'person', p.id, p.full_name, 'trigram', similarity(p.full_name, k.token), 4
       from people p where p.owner_id = v_uid and p.archived_at is null
       order by p.full_name <-> k.token limit 1)
      union all
      (select 'project', pr.id, pr.name, 'trigram', similarity(pr.name, k.token), 5
       from projects pr where pr.owner_id = v_uid
       order by pr.name <-> k.token limit 1)
      union all
      (select 'glossary', g.id, g.term || ' — ' || g.meaning, 'trigram', similarity(g.term, k.token), 6
       from glossary g where g.owner_id = v_uid
       order by g.term <-> k.token limit 1)
    ) c
  ),
  best as (
    select distinct on (ord) ord, token, type, id, display, confidence
    from cands
    where confidence = 'exact' or sim > 0.6
    order by ord, (confidence = 'exact') desc, sim desc, pri
  )
  select coalesce(jsonb_agg(jsonb_build_object('ord', ord, 'token', token, 'type', type, 'id', id,
                                               'display', display, 'confidence', confidence) order by ord), '[]'::jsonb)
  into v_hits from best;

  -- side effect: bookkeeping only, so updated_at does not move (§3)
  update people set last_referenced_at = now()
  where owner_id = v_uid and id in (select (h->>'id')::uuid from jsonb_array_elements(v_hits) h where h->>'type' = 'person');
  update projects set last_referenced_at = now()
  where owner_id = v_uid and id in (select (h->>'id')::uuid from jsonb_array_elements(v_hits) h where h->>'type' = 'project');
  update glossary set last_referenced_at = now()
  where owner_id = v_uid and id in (select (h->>'id')::uuid from jsonb_array_elements(v_hits) h where h->>'type' = 'glossary');

  select jsonb_build_object(
    'matches', coalesce((select jsonb_agg(h - 'ord') from jsonb_array_elements(v_hits) h), '[]'::jsonb),
    'gaps', coalesce((
      select jsonb_agg(t order by o)
      from unnest(p_tokens) with ordinality u(t, o)
      where t is not null and btrim(t) <> ''
        and o::int not in (select (h->>'ord')::int from jsonb_array_elements(v_hits) h)), '[]'::jsonb)
  ) into v_result;
  return v_result;
end;
$$;

-- ── whoami ────────────────────────────────────────────────────────────────────

-- Read-only: who is calling. The MCP server calls it once per request to learn the caller's actor (§6.1),
-- and it raises UNKNOWN_CLIENT / CLIENT_REVOKED for a client that may not act.
create function public.whoami()
returns jsonb
language plpgsql
stable
security invoker
set search_path = public, extensions
as $$
declare
  v_actor text;
begin
  v_actor := private.assert_caller();
  return jsonb_build_object('user_id', auth.uid(), 'client_id', auth.jwt() ->> 'client_id', 'actor', v_actor);
end;
$$;
revoke execute on function public.whoami() from public, anon, authenticated, service_role;
grant  execute on function public.whoami() to authenticated;

-- ── preferences ──────────────────────────────────────────────────────────────

create function public.get_preferences()
returns jsonb
language plpgsql
stable
security invoker
set search_path = public, extensions
as $$
declare
  v jsonb;
begin
  perform private.assert_caller();
  select to_jsonb(p) into v from preferences p where p.owner_id = auth.uid();
  return coalesce(v, jsonb_build_object(
    'me', null, 'items', '[]'::jsonb, 'timezone', 'America/New_York',
    'reminder_offers_declined', 0, 'offer_reminders', true, 'updated_at', null, 'updated_by', null));
end;
$$;

create function public.set_preferences(p_patch jsonb, p_actor text default 'user')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
  v_row preferences;
begin
  perform private.assert_caller(p_actor);
  perform private.assert_patch_keys(p_patch, array['me','items','timezone','offer_reminders'], 'UNKNOWN_PREFERENCE');

  if p_patch ? 'timezone' and not exists (select 1 from pg_timezone_names where name = p_patch ->> 'timezone') then
    perform private.raise_contract('INVALID_TIMEZONE', jsonb_build_object('timezone', p_patch ->> 'timezone'));
  end if;
  if p_patch ? 'items' and jsonb_typeof(p_patch -> 'items') <> 'array' then
    perform private.raise_contract('INVALID_PREFERENCE', jsonb_build_object('key', 'items'));
  end if;
  if p_patch ? 'offer_reminders' and jsonb_typeof(p_patch -> 'offer_reminders') <> 'boolean' then
    perform private.raise_contract('INVALID_PREFERENCE', jsonb_build_object('key', 'offer_reminders'));
  end if;

  insert into preferences (owner_id, updated_by) values (v_uid, p_actor)
  on conflict (owner_id) do nothing;

  update preferences set
    me       = case when p_patch ? 'me' then p_patch ->> 'me' else me end,
    items    = case when p_patch ? 'items' then p_patch -> 'items' else items end,
    timezone = case when p_patch ? 'timezone' then p_patch ->> 'timezone' else timezone end,
    offer_reminders = case when p_patch ? 'offer_reminders' then (p_patch ->> 'offer_reminders')::boolean else offer_reminders end,
    reminder_offers_declined = case when (p_patch ->> 'offer_reminders')::boolean is true then 0 else reminder_offers_declined end,
    updated_by = p_actor
  where owner_id = v_uid
  returning * into v_row;

  return to_jsonb(v_row);
end;
$$;

-- ── OAuth client mapping (sign-in app only) ──────────────────────────────────

create function public.map_oauth_client(p_client_id text, p_actor text, p_label text default null)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_row oauth_clients;
begin
  if (auth.jwt() ->> 'client_id') is not null then
    perform private.raise_contract('SIGN_IN_APP_ONLY');
  end if;
  perform private.assert_caller('user');
  if p_actor not in ('claude', 'chatgpt') then
    perform private.raise_contract('INVALID_ACTOR', jsonb_build_object('actor', p_actor));
  end if;
  if p_client_id is null or btrim(p_client_id) = '' then
    perform private.raise_contract('CLIENT_ID_REQUIRED');
  end if;

  select * into v_row from oauth_clients where client_id = p_client_id;
  if found and v_row.owner_id <> auth.uid() then
    perform private.raise_contract('UNKNOWN_CLIENT');
  end if;
  if found and v_row.revoked_at is not null then
    perform private.raise_contract('CLIENT_REVOKED');
  end if;

  insert into oauth_clients (client_id, actor, label, updated_by)
  values (p_client_id, p_actor, p_label, 'user')
  on conflict (client_id) do update set actor = excluded.actor, label = excluded.label, updated_by = 'user'
  returning * into v_row;
  return to_jsonb(v_row);
end;
$$;

create function public.revoke_oauth_client(p_client_id text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_row oauth_clients;
begin
  if (auth.jwt() ->> 'client_id') is not null then
    perform private.raise_contract('SIGN_IN_APP_ONLY');
  end if;
  perform private.assert_caller('user');

  update oauth_clients set revoked_at = coalesce(revoked_at, now()), updated_by = 'user'
  where client_id = p_client_id and owner_id = auth.uid()
  returning * into v_row;
  if not found then
    perform private.raise_contract('UNKNOWN_CLIENT');
  end if;
  return to_jsonb(v_row);
end;
$$;

revoke execute on function public.decode(text[], text)              from public, anon, authenticated, service_role;
revoke execute on function public.get_preferences()                 from public, anon, authenticated, service_role;
revoke execute on function public.set_preferences(jsonb, text)      from public, anon, authenticated, service_role;
revoke execute on function public.map_oauth_client(text, text, text) from public, anon, authenticated, service_role;
revoke execute on function public.revoke_oauth_client(text)         from public, anon, authenticated, service_role;
grant execute on function public.decode(text[], text)               to authenticated;
grant execute on function public.get_preferences()                  to authenticated;
grant execute on function public.set_preferences(jsonb, text)       to authenticated;
grant execute on function public.map_oauth_client(text, text, text) to authenticated;
grant execute on function public.revoke_oauth_client(text)          to authenticated;
