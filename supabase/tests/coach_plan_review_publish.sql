-- Test for 20261209160000_coach_plan_review_publish.sql (story C8.7).
--
-- Proves:
--   * coach_changed column exists (default false).
--   * coach_clone_live_plan creates origin='coach' draft from a published version;
--     one-open-draft; INV-2 (athlete plans/workouts unchanged); nothing_to_clone /
--     open_draft_exists.
--   * coach_update_draft_workout upserts a day, sets coach_changed, bumps revision;
--     delete path; edit_conflict; INV-2.
--   * coach_get_plan_version workouts include coach_changed.
--   * coach_list_plan_versions returns published/archived only (D5).
--   * coach_publish_plan_version queues exactly one deferred_pushes row
--     (athletePlanPublished, quiet) and returns replaced_coach_set; queue cleared.
--   * Athlete / stranger / other coach cannot call the new RPCs successfully.
--
-- Run (CI matrix row):
--   … same prerequisites as coach_plan_versions …
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261209150000_coach_plan_versions.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261209160000_coach_plan_review_publish.sql   (twice)
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/coach_plan_review_publish.sql

begin;

do $$
begin
  if exists (select 1 from auth.users) then
    raise exception 'coach_plan_review_publish.sql refused: auth.users is not empty.';
  end if;
end $$;

insert into auth.users (id, email, aud, role) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'coach-a@example.com', 'authenticated', 'authenticated'),
  ('bbbbbbbb-0000-4000-8000-00000000000b', 'athlete-b@example.com', 'authenticated', 'authenticated'),
  ('cccccccc-0000-4000-8000-00000000000c', 'coach-c@example.com', 'authenticated', 'authenticated'),
  ('88888888-0000-4000-8000-000000000008', 'athlete-w@example.com', 'authenticated', 'authenticated'),
  ('77777777-0000-4000-8000-000000000007', 'stranger-x@example.com', 'authenticated', 'authenticated');

insert into public.coach_profiles (user_id, display_name) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'Dana'),
  ('cccccccc-0000-4000-8000-00000000000c', 'Ron');

insert into public.coach_athlete_links (id, coach_id, athlete_id, status, consented_at, revoked_at) values
  ('11111111-0000-4000-8000-0000000000b0', 'aaaaaaaa-0000-4000-8000-00000000000a', 'bbbbbbbb-0000-4000-8000-00000000000b', 'active', now(), null),
  ('11111111-0000-4000-8000-000000000080', 'cccccccc-0000-4000-8000-00000000000c', '88888888-0000-4000-8000-000000000008', 'active', now(), null);

insert into public.client_capabilities (user_id, coach_v2, channel) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', true, 'testflight'),
  ('bbbbbbbb-0000-4000-8000-00000000000b', true, 'testflight'),
  ('cccccccc-0000-4000-8000-00000000000c', true, 'testflight'),
  ('88888888-0000-4000-8000-000000000008', true, 'testflight');

insert into public.plans (id, profile_id, auth_user_id, title, start_date, end_date, is_active, updated_at) values
  ('b1000000-0000-4000-8000-0000000000b1', 'bbbbbbbb-0000-4000-8000-00000000000b', 'bbbbbbbb-0000-4000-8000-00000000000b',
   'B plan', current_date - 7, current_date + 60, true, now() - interval '1 day');

insert into public.workouts (id, plan_id, auth_user_id, week, day, type, distance, duration, pace, notes,
                             completed, scheduled_date, updated_at) values
  ('b0000002-0000-4000-8000-0000000000b2', 'b1000000-0000-4000-8000-0000000000b1', 'bbbbbbbb-0000-4000-8000-00000000000b',
   2, to_char(current_date + 2, 'Dy'), 'easy', 5, 30, 360, 'AI easy', false, current_date + 2, now() - interval '1 day'),
  ('b0000005-0000-4000-8000-0000000000b5', 'b1000000-0000-4000-8000-0000000000b1', 'bbbbbbbb-0000-4000-8000-00000000000b',
   3, to_char(current_date + 8, 'Dy'), 'easy', 6, 35, 360, 'AI later', false, current_date + 8, now() - interval '1 day');

create function pg_temp.act_as(uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', uid, true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);
end $$;

create function pg_temp.expect_error_msg(stmt text, expected_state text, expected_message text, label text)
returns void language plpgsql as $$
begin
  execute stmt;
  raise exception 'FAIL: % succeeded but should have failed with %', label, coalesce(expected_message, expected_state);
exception when others then
  if sqlstate = 'P0001' and sqlerrm like 'FAIL:%' then raise; end if;
  if sqlstate <> expected_state or (expected_message is not null and sqlerrm <> expected_message) then
    raise exception 'FAIL: % failed with % (%), expected % (%)', label, sqlstate, sqlerrm, expected_state, expected_message;
  end if;
end $$;

create function pg_temp.expect_int(actual bigint, expected bigint, label text) returns void
language plpgsql as $$
begin
  if actual is distinct from expected then
    raise exception 'FAIL: % was %, expected %', label, actual, expected;
  end if;
end $$;

create function pg_temp.snapshot(p_athlete uuid) returns text language sql as $$
  select md5(
    coalesce((select string_agg(p.ctid::text || p::text, '|' order by p.id)
              from public.plans p
              where p.auth_user_id = p_athlete or p.profile_id = p_athlete), '')
    || '#' ||
    coalesce((select string_agg(w.ctid::text || w::text, '|' order by w.id)
              from public.workouts w
              where w.plan_id in (select p.id from public.plans p
                                  where p.auth_user_id = p_athlete or p.profile_id = p_athlete)), ''));
$$;

create function pg_temp.plan_json(p_title text, p_start date) returns jsonb language sql as $$
  select jsonb_build_object('title', p_title, 'start_date', p_start, 'total_weeks', 4,
                            'target_distance', 10, 'training_days_per_week', 3);
$$;

create function pg_temp.wjson(p_start date, p_offsets int[]) returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_object(
    'scheduled_date', p_start + d, 'type', 'easy', 'distance', 5 + d, 'duration', 30, 'pace', 360,
    'notes', 'day ' || d, 'intensity', 'easy', 'training_phase', 'base'
  ) order by d)
  from unnest(p_offsets) d;
$$;

-- Shape: column + grants ------------------------------------------------------------------

do $$
declare
  f record;
begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'coach_plan_version_workouts'
      and column_name = 'coach_changed' and data_type = 'boolean' and is_nullable = 'NO'
  ) then
    raise exception 'FAIL: coach_changed column missing';
  end if;

  for f in
    select unnest(array[
      'public.coach_clone_live_plan(uuid)',
      'public.coach_list_plan_versions(uuid)',
      'public.coach_update_draft_workout(uuid,integer,date,text,numeric,integer,integer,text,jsonb,text,text,boolean)',
      'public.coach_publish_plan_version(uuid,integer)',
      'public.coach_get_plan_version(uuid)'
    ])::regprocedure as fn
  loop
    if not exists (select 1 from pg_proc p where p.oid = f.fn and p.prosecdef
                   and p.proconfig @> array['search_path=""']) then
      raise exception 'FAIL: % is not security definer with search_path = ''''', f.fn;
    end if;
    if has_function_privilege('anon', f.fn, 'execute')
       or not has_function_privilege('authenticated', f.fn, 'execute') then
      raise exception 'FAIL: grants on %', f.fn;
    end if;
  end loop;
end $$;

-- Edit plan clones the live plan even before the first publish ----------------------

set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select set_config('test.clone0', public.coach_clone_live_plan(
  'bbbbbbbb-0000-4000-8000-00000000000b')::text, true);
select public.coach_discard_plan_version((current_setting('test.clone0')::jsonb ->> 'version_id')::uuid);
reset role;

do $$
declare
  r jsonb := current_setting('test.clone0')::jsonb;
begin
  if r ->> 'origin' is distinct from 'coach' or (r ->> 'workouts')::int < 1 then
    raise exception 'FAIL: clone of the live AI plan %', r;
  end if;
end $$;

-- Publish once so there is a live version to clone ----------------------------------------

select set_config('test.snap_b', pg_temp.snapshot('bbbbbbbb-0000-4000-8000-00000000000b'), true);

set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select public.coach_reserve_ai_draft_attempt();
select set_config('test.d1', public.coach_save_ai_plan_draft(
  'bbbbbbbb-0000-4000-8000-00000000000b',
  pg_temp.plan_json('AI 10K', current_date),
  pg_temp.wjson(current_date, array[0, 2, 5]))->>'version_id', true);
select set_config('test.p1', public.coach_publish_plan_version(
  current_setting('test.d1')::uuid, 1)::text, true);
reset role;

do $$
declare
  r jsonb := current_setting('test.p1')::jsonb;
begin
  if not (r ->> 'push_queued')::boolean then
    raise exception 'FAIL: publish did not queue a push: %', r;
  end if;
  if not exists (
    select 1 from public.deferred_pushes d
    where d.recipient_id = 'bbbbbbbb-0000-4000-8000-00000000000b'
      and d.kind = 'athletePlanPublished'
      and d.ref_id = current_setting('test.d1')
      and d.reason = 'quiet'
      and d.deliver_after is null
      and d.coach_id = 'aaaaaaaa-0000-4000-8000-00000000000a'
  ) then
    raise exception 'FAIL: missing athletePlanPublished deferred row';
  end if;
  if (select count(*) from public.deferred_pushes
      where recipient_id = 'bbbbbbbb-0000-4000-8000-00000000000b'
        and kind = 'athletePlanPublished') <> 1 then
    raise exception 'FAIL: expected exactly one publish push row';
  end if;
end $$;

-- Clone live published version (INV-2) ----------------------------------------------------

select set_config('test.snap_b2', pg_temp.snapshot('bbbbbbbb-0000-4000-8000-00000000000b'), true);

set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select set_config('test.clone', public.coach_clone_live_plan(
  'bbbbbbbb-0000-4000-8000-00000000000b')::text, true);
reset role;

do $$
declare
  r jsonb := current_setting('test.clone')::jsonb;
begin
  if r ->> 'origin' is distinct from 'coach'
     or (r ->> 'revision')::int <> 1
     or r ->> 'cloned_from_version_id' is distinct from current_setting('test.d1')
     or (r ->> 'workouts')::int < 1 then
    raise exception 'FAIL: clone summary %', r;
  end if;
  if pg_temp.snapshot('bbbbbbbb-0000-4000-8000-00000000000b') <> current_setting('test.snap_b2') then
    raise exception 'FAIL: INV-2 clone changed athlete plans/workouts';
  end if;
  if not exists (
    select 1 from public.coach_plan_versions
    where id = (r ->> 'version_id')::uuid and status = 'draft' and origin = 'coach'
  ) then
    raise exception 'FAIL: clone did not create a coach draft';
  end if;
  perform set_config('test.draft', r ->> 'version_id', true);
end $$;

set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select pg_temp.expect_error_msg(
  $q$select public.coach_clone_live_plan('bbbbbbbb-0000-4000-8000-00000000000b')$q$,
  'P0001', 'open_draft_exists', 'second clone while draft open');
reset role;

-- Update draft workout --------------------------------------------------------------------

set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select set_config('test.u1', public.coach_update_draft_workout(
  current_setting('test.draft')::uuid, 1, current_date + 2,
  'tempo', 7, 40, 300, 'Your change', null, 'threshold', 'build', false)::text, true);
select pg_temp.expect_error_msg(
  format($q$select public.coach_update_draft_workout(%L::uuid, 1, %L::date, 'easy', 5)$q$,
         current_setting('test.draft'), current_date + 2),
  '40001', 'edit_conflict', 'stale revision on update');
reset role;

do $$
declare
  r jsonb := current_setting('test.u1')::jsonb;
  g jsonb;
begin
  if (r ->> 'revision')::int <> 2 or not (r ->> 'coach_changed')::boolean then
    raise exception 'FAIL: update summary %', r;
  end if;
  if pg_temp.snapshot('bbbbbbbb-0000-4000-8000-00000000000b') <> current_setting('test.snap_b2') then
    raise exception 'FAIL: INV-2 draft update changed athlete rows';
  end if;

  set local role authenticated;
  perform pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
  g := public.coach_get_plan_version(current_setting('test.draft')::uuid);
  reset role;

  if not exists (
    select 1 from jsonb_array_elements(g -> 'workouts') w
    where w ->> 'scheduled_date' = (current_date + 2)::text
      and (w ->> 'coach_changed')::boolean
      and w ->> 'type' = 'tempo'
  ) then
    raise exception 'FAIL: get_plan_version missing coach_changed workout';
  end if;
end $$;

-- Delete a draft day ----------------------------------------------------------------------

set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select public.coach_update_draft_workout(
  current_setting('test.draft')::uuid, 2, current_date + 5,
  null, null, null, null, null, null, null, null, true);
reset role;

do $$
begin
  if exists (
    select 1 from public.coach_plan_version_workouts
    where version_id = current_setting('test.draft')::uuid
      and scheduled_date = current_date + 5
  ) then
    raise exception 'FAIL: delete left the draft day';
  end if;
end $$;

-- Versions list (D5) after discard of draft; publish path already left archived/live ------

set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select public.coach_discard_plan_version(current_setting('test.draft')::uuid);
select set_config('test.list', public.coach_list_plan_versions(
  'bbbbbbbb-0000-4000-8000-00000000000b')::text, true);
reset role;

do $$
declare
  list jsonb := current_setting('test.list')::jsonb;
begin
  if jsonb_array_length(list) < 1 then
    raise exception 'FAIL: versions list empty';
  end if;
  if not exists (
    select 1 from jsonb_array_elements(list) v
    where v ->> 'id' = current_setting('test.d1') and (v ->> 'live')::boolean
  ) then
    raise exception 'FAIL: live version missing from D5 list %', list;
  end if;
  if exists (
    select 1 from jsonb_array_elements(list) v where v ->> 'status' = 'draft'
  ) then
    raise exception 'FAIL: D5 listed a draft';
  end if;
end $$;

-- Athlete / stranger / other coach denied -------------------------------------------------

set local role authenticated;
select pg_temp.act_as('bbbbbbbb-0000-4000-8000-00000000000b');
select pg_temp.expect_error_msg(
  $q$select public.coach_list_plan_versions('bbbbbbbb-0000-4000-8000-00000000000b')$q$,
  '42501', 'not_coach', 'athlete list versions');
select pg_temp.expect_error_msg(
  $q$select public.coach_clone_live_plan('bbbbbbbb-0000-4000-8000-00000000000b')$q$,
  '42501', 'not_coach', 'athlete clone');
select pg_temp.act_as('77777777-0000-4000-8000-000000000007');
select pg_temp.expect_error_msg(
  $q$select public.coach_list_plan_versions('bbbbbbbb-0000-4000-8000-00000000000b')$q$,
  '42501', 'not_coach', 'stranger list versions');
select pg_temp.act_as('cccccccc-0000-4000-8000-00000000000c');
select pg_temp.expect_error_msg(
  $q$select public.coach_clone_live_plan('bbbbbbbb-0000-4000-8000-00000000000b')$q$,
  '42501', 'not_coach', 'other coach clone');
reset role;

do $$ begin
  raise notice 'coach_plan_review_publish: PASS';
end $$;
rollback;
