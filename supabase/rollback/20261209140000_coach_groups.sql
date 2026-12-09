-- Rollback for 20261209140000_coach_groups.sql (C8.14, M11, Batch E).
--
-- NADAV ONLY. Agents never run this file. Read docs/coach-v2-rollback.md first.
--
-- Do not run it while M9 (club broadcasts, C8.12) is applied: M9 reads coach_groups
-- and the link's group_id. Roll back newer files first, newest first.
--
-- Data-preserving:
--   * coach_groups stays, with every club row (still owner select only). Re-applying
--     the migration finds them and the backfill changes nothing.
--   * coach_invites.group_id and coach_athlete_links.group_id stay, with their values.
--   * set_plan_mode, save_group_plan_settings and get_or_create_my_invite go back to
--     Story 1.7's bodies (Plan Mode locks again after the first choice),
--     lookup_invite to Story 1.8's (no group columns), join_coach_v2 to M5a's (the
--     new link gets no club) and get_my_coach to Story 3.3's.
--   * The club RPCs and the M11 helpers are dropped.
--   * Story 1.2's one-active-invite-per-coach index comes back. A coach with several
--     clubs has several active invites; every one but the default club's (the oldest
--     club) is set inactive first. The rows stay. The counts are printed.
--
-- What clients see after this runs: builds with clubs get PGRST202 from the club RPCs
-- and show the club list's load failure; the consent screen drops the club line (no
-- group_name). Plan Mode and the default club's invite keep working through the
-- Story 1.7 columns, which M11 kept in step. Older builds see no change.

begin;

-- Story 1.2 invariant: at most one active invite per coach. Keep the default club's
-- invite (or the coach's ungrouped one when no club has an active invite).
do $$
declare
  v_deactivated bigint;
begin
  with ranked as (
    select ci.id,
           row_number() over (
             partition by ci.coach_id
             order by (g.id is null), g.created_at, g.id, ci.created_at, ci.id
           ) as rn
    from public.coach_invites ci
    left join public.coach_groups g on g.id = ci.group_id
    where ci.active
  )
  update public.coach_invites ci
     set active = false
    from ranked r
   where r.id = ci.id
     and r.rn > 1;
  get diagnostics v_deactivated = row_count;
  raise notice 'coach_groups rollback: deactivated % extra club invites', v_deactivated;
end $$;

drop index if exists public.coach_invites_one_active_per_group;
drop index if exists public.coach_invites_one_active_ungrouped_per_coach;
create unique index if not exists coach_invites_one_active_per_coach
  on public.coach_invites (coach_id) where active;

-- Story 1.7 -------------------------------------------------------------------

create or replace function public.set_plan_mode(mode text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null
     or not exists (select 1 from public.coach_profiles where user_id = v_uid) then
    raise exception 'not a coach' using errcode = '42501';
  end if;

  if mode is null or mode not in ('group', 'individual') then
    raise exception 'invalid_plan_mode' using errcode = '23514';
  end if;

  update public.coach_profiles
  set plan_mode = mode
  where user_id = v_uid
    and plan_mode is null;

  if not found then
    raise exception 'plan_mode_locked' using errcode = 'P0001';
  end if;

  return mode;
end;
$$;

create or replace function public.save_group_plan_settings(
  goal text,
  target_distance text,
  race_date date,
  level text,
  runs_per_week int
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_mode text;
  v_days int;
  v_weeks int;
  v_min int;
begin
  if v_uid is null
     or not exists (select 1 from public.coach_profiles where user_id = v_uid) then
    raise exception 'not a coach' using errcode = '42501';
  end if;

  select cp.plan_mode into v_mode
  from public.coach_profiles cp
  where cp.user_id = v_uid;

  if v_mode is distinct from 'group' then
    raise exception 'plan_mode_not_group' using errcode = '42501';
  end if;

  if goal is null or goal not in ('habit', 'speed', 'distance')
     or target_distance is null or target_distance not in ('5k', '10k', 'half-marathon', 'marathon')
     or level is null or level not in ('beginner', 'intermediate', 'advanced')
     or runs_per_week is null or runs_per_week < 2 or runs_per_week > 7
     or race_date is null then
    raise exception 'invalid_group_plan' using errcode = '23514';
  end if;

  v_days := race_date - current_date;
  if v_days < 0 then
    raise exception 'race_date_in_past' using errcode = '22007';
  end if;

  v_min := case target_distance
    when '5k' then 4
    when '10k' then 6
    when 'half-marathon' then 8
    when 'marathon' then 12
    else null
  end;

  v_weeks := ceil(v_days / 7.0)::int;
  if v_weeks < v_min then
    raise exception 'race_too_close' using errcode = '22007';
  end if;

  insert into public.coach_group_plans as g (
    coach_id, goal, target_distance, race_date, level, runs_per_week, updated_at
  ) values (
    v_uid, goal, target_distance, race_date, level, runs_per_week, now()
  )
  on conflict (coach_id) do update set
    goal = excluded.goal,
    target_distance = excluded.target_distance,
    race_date = excluded.race_date,
    level = excluded.level,
    runs_per_week = excluded.runs_per_week,
    updated_at = now();
end;
$$;

create or replace function public.get_or_create_my_invite()
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  -- 31 characters, no 0/O/1/I/L.
  v_alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  v_uid uuid := auth.uid();
  v_mode text;
  v_code text;
  v_bytes bytea;
  v_attempt int := 0;
  v_i int;
begin
  if v_uid is null
     or not exists (select 1 from public.coach_profiles where user_id = v_uid) then
    raise exception 'not a coach' using errcode = '42501';
  end if;

  select cp.plan_mode into v_mode
  from public.coach_profiles cp
  where cp.user_id = v_uid;

  if v_mode is null then
    raise exception 'plan_mode_not_set' using errcode = 'P0001';
  end if;

  if v_mode = 'group' and not exists (
    select 1 from public.coach_group_plans g where g.coach_id = v_uid
  ) then
    raise exception 'plan_mode_not_set' using errcode = 'P0001';
  end if;

  loop
    select ci.code into v_code
    from public.coach_invites ci
    where ci.coach_id = v_uid and ci.active;
    if found then
      return v_code;
    end if;

    v_attempt := v_attempt + 1;
    if v_attempt > 20 then
      raise exception 'could not generate an invite code';
    end if;

    v_bytes := decode(replace(gen_random_uuid()::text, '-', ''), 'hex');
    v_code := '';
    for v_i in 0..5 loop
      v_code := v_code || substr(v_alphabet, (get_byte(v_bytes, v_i) % length(v_alphabet)) + 1, 1);
    end loop;

    begin
      insert into public.coach_invites (coach_id, code) values (v_uid, v_code);
      return v_code;
    exception when unique_violation then
      null;
    end;
  end loop;
end;
$$;

-- Story 1.8 -------------------------------------------------------------------

drop function if exists public.lookup_invite(text);

create or replace function public.lookup_invite(code text)
returns table (
  invite_id uuid,
  coach_id uuid,
  display_name text,
  plan_mode text,
  goal text,
  target_distance text,
  race_date date,
  level text,
  runs_per_week integer
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;

  return query
  select
    ci.id,
    cp.user_id,
    cp.display_name,
    cp.plan_mode,
    gp.goal,
    gp.target_distance,
    gp.race_date,
    gp.level,
    gp.runs_per_week
  from public.coach_invites ci
  join public.coach_profiles cp on cp.user_id = ci.coach_id
  left join public.coach_group_plans gp
    on gp.coach_id = cp.user_id
   and cp.plan_mode = 'group'
  where ci.active
    and upper(ci.code) = upper(btrim(lookup_invite.code));
end;
$$;

-- M5a -------------------------------------------------------------------------

create or replace function public.join_coach_v2(
  code text,
  expected_invite_id uuid,
  expected_coach_id uuid,
  expected_athlete_id uuid,
  p_consent_version integer
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_invite uuid;
  v_coach uuid;
  v_name text;
  v_active boolean;
  v_existing_coach uuid;
  v_existing_name text;
  v_link_id uuid;
  v_consented_at timestamptz;
  v_ack timestamptz;
begin
  if v_uid is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;

  if p_consent_version is null or p_consent_version not in (1, 2) then
    raise exception 'bad_consent_version' using errcode = '22023';
  end if;

  if v_uid is distinct from expected_athlete_id then
    raise exception 'consenting athlete changed' using errcode = '42501';
  end if;

  select ci.id, ci.coach_id, cp.display_name, ci.active
    into v_invite, v_coach, v_name, v_active
  from public.coach_invites ci
  join public.coach_profiles cp on cp.user_id = ci.coach_id
  where upper(ci.code) = upper(btrim(join_coach_v2.code))
  limit 1
  for share of ci;

  if not found or v_active is not true then
    raise exception 'invalid_code' using errcode = 'P0001';
  end if;

  if v_invite is distinct from expected_invite_id
     or v_coach is distinct from expected_coach_id then
    raise exception 'consent_mismatch' using errcode = 'P0001';
  end if;

  if v_coach = v_uid then
    raise exception 'cannot_join_self' using errcode = 'P0001';
  end if;

  insert into public.coach_athlete_links
    (coach_id, athlete_id, status, consented_at, consent_version, consent_acknowledged_at)
  values
    (v_coach, v_uid, 'active', now(), p_consent_version,
     case when p_consent_version >= 2 then now() else null end)
  on conflict (athlete_id) where status = 'active' do nothing
  returning id, consented_at, consent_acknowledged_at into v_link_id, v_consented_at, v_ack;

  if found then
    return jsonb_build_object(
      'status', 'joined',
      'link_id', v_link_id,
      'consented_at', v_consented_at,
      'coach_id', v_coach,
      'display_name', v_name,
      'consent_version', p_consent_version,
      'consent_acknowledged_at', v_ack
    );
  end if;

  select l.coach_id, cp.display_name
    into v_existing_coach, v_existing_name
  from public.coach_athlete_links l
  join public.coach_profiles cp on cp.user_id = l.coach_id
  where l.athlete_id = v_uid
    and l.status = 'active';

  if not found then
    raise exception 'active link changed' using errcode = '40001';
  end if;

  return jsonb_build_object(
    'status', 'already_linked',
    'coach_id', v_existing_coach,
    'display_name', v_existing_name
  );
end;
$$;

-- Story 3.3 -------------------------------------------------------------------

create or replace function public.get_my_coach()
returns table (coach_id uuid, display_name text, plan_mode text)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;

  return query
  select
    l.coach_id,
    coalesce(nullif(btrim(cp.display_name), ''), 'Coach'),
    cp.plan_mode
  from public.coach_athlete_links l
  join public.coach_profiles cp on cp.user_id = l.coach_id
  where l.athlete_id = auth.uid()
    and l.status = 'active'
  limit 1;
end;
$$;

-- M11 functions ---------------------------------------------------------------

drop function if exists public.create_coach_group(text, text, text, text, date, text, int);
drop function if exists public.update_coach_group(uuid, text, text, text, text, date, text, int);
drop function if exists public.delete_coach_group(uuid);
drop function if exists public.move_athlete_to_group(uuid, uuid);
drop function if exists public.get_or_create_group_invite(uuid);
drop function if exists public.coach_groups_backfill();
drop function if exists public.coach_group_invite_code(uuid, uuid);
drop function if exists public.coach_groups_sync_profile(uuid);
drop function if exists public.coach_group_adopt_orphans(uuid, uuid);
drop function if exists public.coach_group_settings_json(text, text, date, text, int);
drop function if exists public.coach_legacy_group_settings(uuid);
drop function if exists public.coach_default_group_id(uuid);

-- Grants ----------------------------------------------------------------------

revoke all on function public.set_plan_mode(text) from public, anon;
grant execute on function public.set_plan_mode(text) to authenticated;
revoke all on function public.save_group_plan_settings(text, text, date, text, int) from public, anon;
grant execute on function public.save_group_plan_settings(text, text, date, text, int) to authenticated;
revoke all on function public.get_or_create_my_invite() from public, anon;
grant execute on function public.get_or_create_my_invite() to authenticated;
revoke all on function public.lookup_invite(text) from public, anon;
grant execute on function public.lookup_invite(text) to authenticated;
revoke all on function public.join_coach_v2(text, uuid, uuid, uuid, integer) from public, anon;
grant execute on function public.join_coach_v2(text, uuid, uuid, uuid, integer) to authenticated;
revoke all on function public.get_my_coach() from public, anon;
grant execute on function public.get_my_coach() to authenticated;

commit;
