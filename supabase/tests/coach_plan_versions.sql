-- Test for 20261209150000_coach_plan_versions.sql (story C8.6, M7, Batch D; and the
-- C8.7 publish contract it owns).
--
-- Proves:
--   * Shape: RLS on both version tables, one coach select policy (owner + active
--     link) and no athlete policy, no client write grant, no client grant on the
--     version workouts, the settings and the usage tables. The workouts foreign key
--     is ON DELETE SET NULL. Client RPCs are security definer with search_path = ''
--     and not callable by anon; internal ones are not callable by clients. The
--     default daily cap is 5.
--   * INV-2: saving and replacing an AI draft leaves the athlete's plans and
--     workouts byte-identical (row text and ctid, so updated_at and any rewrite of
--     a row are covered).
--   * INV-1: the athlete, a stranger and another coach cannot read a draft: direct
--     selects return 0 rows or are denied, and every function granted to
--     authenticated that reads a version table (enumerated from pg_proc) refuses
--     them. The athlete cannot write the tables.
--   * INV-4: after a draft save there is no athlete_plan_update_queue row and no
--     coach_athlete_events row; the version is status draft.
--   * One open draft per athlete; a new save replaces it. Discard deletes it.
--   * Save errors: v2_unavailable, link_inactive, not_coach, ai_paused, bad plan and
--     bad workouts; none of them writes anything.
--   * Cap: the configurable daily cap stops the next reserve (ai_draft_cap_reached);
--     coach_ai_draft_quota reports used / limit / remaining, per coach. Saves do not
--     re-count; coach_plan_draft reserves before the model runs.
--   * Publish: stale revision, link inactive, v2_unavailable, empty version.
--     INV-3: a failure mid-publish (a trigger that raises on the third workout)
--     leaves the athlete's rows byte-identical and the draft and queue row as
--     they were. First publish: a new coach-published plan, the AI plan inactive
--     with every row kept, workouts from today locked with published_version_id,
--     past and completed days skipped, the queue row deleted, a diff summary.
--     Second publish: same plan, not-completed rows from today replaced, past and
--     completed rows untouched, the previous version archived.
--   * AC9 (C7.11 parity extended to the drafts tables): leave_coach and
--     coach_remove_athlete delete that coach's drafts for that athlete and their
--     workouts; published and archived versions stay but no coach read returns
--     them; other pairs are untouched.
--   * Account deletion: purge_coach_data_for_deleted_account removes versions as
--     coach and as athlete, and the coach's usage rows; workouts that pointed at a
--     purged version keep their rows with published_version_id null.
--
-- Raises on the first failure; prints "coach_plan_versions: PASS" otherwise.
-- Inserts auth.users rows. Refuses to run if auth.users is not empty, so it can
-- only run on a blank throwaway Postgres (supabase/postgres image), never production.
--
-- Run (CI's matrix row lists the same files):
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/coach_plan_locks_fixture.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261114210000_coach_role_and_invites.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261115091000_coach_athlete_links.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261115194500_leave_coach.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261114130000_runs_workout_link.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261117120000_complete_run_workout.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261117163000_replace_group_training_plan.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261117164500_coach_read_rpcs.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261121100000_coach_v2_gate.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261121130000_coach_last_seen_and_events.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261121160000_coach_link_end.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261122100000_push_tokens_and_prefs.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261127100000_coach_workout_locks.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261127110000_coach_plan_locks.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261203120000_coach_get_athletes_workouts_v2.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261207120000_athlete_add_own_workout.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261209150000_coach_plan_versions.sql   (twice)
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/coach_plan_versions.sql

begin;

do $$
begin
  if exists (select 1 from auth.users) then
    raise exception 'coach_plan_versions.sql refused: auth.users is not empty. Run it only on a blank throwaway Postgres.';
  end if;
end $$;

-- Users: A (Dana) coaches B, E, F, K, V (not v2) and had R (revoked). C (Ron)
-- coaches W. X is a stranger.
insert into auth.users (id, email, aud, role) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'coach-a@example.com', 'authenticated', 'authenticated'),
  ('bbbbbbbb-0000-4000-8000-00000000000b', 'athlete-b@example.com', 'authenticated', 'authenticated'),
  ('eeeeeeee-0000-4000-8000-00000000000e', 'athlete-e@example.com', 'authenticated', 'authenticated'),
  ('ffffffff-0000-4000-8000-00000000000f', 'athlete-f@example.com', 'authenticated', 'authenticated'),
  ('14141414-0000-4000-8000-000000000014', 'athlete-k@example.com', 'authenticated', 'authenticated'),
  ('66666666-0000-4000-8000-000000000006', 'athlete-v@example.com', 'authenticated', 'authenticated'),
  ('dddddddd-0000-4000-8000-00000000000d', 'athlete-r@example.com', 'authenticated', 'authenticated'),
  ('cccccccc-0000-4000-8000-00000000000c', 'coach-c@example.com', 'authenticated', 'authenticated'),
  ('88888888-0000-4000-8000-000000000008', 'athlete-w@example.com', 'authenticated', 'authenticated'),
  ('77777777-0000-4000-8000-000000000007', 'stranger-x@example.com', 'authenticated', 'authenticated');

insert into public.coach_profiles (user_id, display_name) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'Dana'),
  ('cccccccc-0000-4000-8000-00000000000c', 'Ron');

insert into public.coach_athlete_links (id, coach_id, athlete_id, status, consented_at, revoked_at) values
  ('11111111-0000-4000-8000-0000000000b0', 'aaaaaaaa-0000-4000-8000-00000000000a', 'bbbbbbbb-0000-4000-8000-00000000000b', 'active', now(), null),
  ('11111111-0000-4000-8000-0000000000e0', 'aaaaaaaa-0000-4000-8000-00000000000a', 'eeeeeeee-0000-4000-8000-00000000000e', 'active', now(), null),
  ('11111111-0000-4000-8000-0000000000f0', 'aaaaaaaa-0000-4000-8000-00000000000a', 'ffffffff-0000-4000-8000-00000000000f', 'active', now(), null),
  ('11111111-0000-4000-8000-000000000014', 'aaaaaaaa-0000-4000-8000-00000000000a', '14141414-0000-4000-8000-000000000014', 'active', now(), null),
  ('11111111-0000-4000-8000-000000000060', 'aaaaaaaa-0000-4000-8000-00000000000a', '66666666-0000-4000-8000-000000000006', 'active', now(), null),
  ('11111111-0000-4000-8000-0000000000d0', 'aaaaaaaa-0000-4000-8000-00000000000a', 'dddddddd-0000-4000-8000-00000000000d', 'revoked', now() - interval '2 days', now() - interval '1 day'),
  ('11111111-0000-4000-8000-000000000080', 'cccccccc-0000-4000-8000-00000000000c', '88888888-0000-4000-8000-000000000008', 'active', now(), null);

insert into public.client_capabilities (user_id, coach_v2, channel) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', true, 'testflight'),
  ('bbbbbbbb-0000-4000-8000-00000000000b', true, 'testflight'),
  ('eeeeeeee-0000-4000-8000-00000000000e', true, 'testflight'),
  ('ffffffff-0000-4000-8000-00000000000f', true, 'testflight'),
  ('14141414-0000-4000-8000-000000000014', true, 'testflight'),
  ('66666666-0000-4000-8000-000000000006', false, 'app_store'),
  ('dddddddd-0000-4000-8000-00000000000d', true, 'testflight'),
  ('cccccccc-0000-4000-8000-00000000000c', true, 'testflight'),
  ('88888888-0000-4000-8000-000000000008', true, 'testflight');

-- Active plans, started a week ago. updated_at is set in the past so any write
-- that touches a row would change it (the snapshot also compares ctid).
insert into public.plans (id, profile_id, auth_user_id, title, start_date, end_date, is_active, updated_at) values
  ('b1000000-0000-4000-8000-0000000000b1', 'bbbbbbbb-0000-4000-8000-00000000000b', 'bbbbbbbb-0000-4000-8000-00000000000b', 'B plan', current_date - 7, current_date + 60, true, now() - interval '1 day'),
  ('e1000000-0000-4000-8000-0000000000e1', 'eeeeeeee-0000-4000-8000-00000000000e', 'eeeeeeee-0000-4000-8000-00000000000e', 'E plan', current_date - 7, current_date + 60, true, now() - interval '1 day'),
  ('f1000000-0000-4000-8000-0000000000f1', 'ffffffff-0000-4000-8000-00000000000f', 'ffffffff-0000-4000-8000-00000000000f', 'F plan', current_date - 7, current_date + 60, true, now() - interval '1 day'),
  ('14100000-0000-4000-8000-000000000141', '14141414-0000-4000-8000-000000000014', '14141414-0000-4000-8000-000000000014', 'K plan', current_date - 7, current_date + 60, true, now() - interval '1 day'),
  ('61000000-0000-4000-8000-000000000061', '66666666-0000-4000-8000-000000000006', '66666666-0000-4000-8000-000000000006', 'V plan', current_date - 7, current_date + 60, true, now() - interval '1 day'),
  ('81000000-0000-4000-8000-000000000081', '88888888-0000-4000-8000-000000000008', '88888888-0000-4000-8000-000000000008', 'W plan', current_date - 7, current_date + 60, true, now() - interval '1 day');

-- B: a past row, two future AI rows, a locked coach row the athlete skipped, a
-- completed future row.
insert into public.workouts (id, plan_id, auth_user_id, week, day, type, distance, duration, pace, notes,
                             completed, scheduled_date, updated_at) values
  ('b0000001-0000-4000-8000-0000000000b1', 'b1000000-0000-4000-8000-0000000000b1', 'bbbbbbbb-0000-4000-8000-00000000000b',
   1, to_char(current_date - 2, 'Dy'), 'easy', 4, 25, 370, 'past', false, current_date - 2, now() - interval '1 day'),
  ('b0000002-0000-4000-8000-0000000000b2', 'b1000000-0000-4000-8000-0000000000b1', 'bbbbbbbb-0000-4000-8000-00000000000b',
   2, to_char(current_date + 2, 'Dy'), 'easy', 5, 30, 360, 'AI easy', false, current_date + 2, now() - interval '1 day'),
  ('b0000004-0000-4000-8000-0000000000b4', 'b1000000-0000-4000-8000-0000000000b1', 'bbbbbbbb-0000-4000-8000-00000000000b',
   2, to_char(current_date + 4, 'Dy'), 'long', 12, 80, 380, 'done early', true, current_date + 4, now() - interval '1 day'),
  ('b0000005-0000-4000-8000-0000000000b5', 'b1000000-0000-4000-8000-0000000000b1', 'bbbbbbbb-0000-4000-8000-00000000000b',
   3, to_char(current_date + 8, 'Dy'), 'easy', 6, 35, 360, 'AI later', false, current_date + 8, now() - interval '1 day'),
  ('e0000001-0000-4000-8000-0000000000e1', 'e1000000-0000-4000-8000-0000000000e1', 'eeeeeeee-0000-4000-8000-00000000000e',
   2, to_char(current_date + 2, 'Dy'), 'easy', 5, 30, 360, null, false, current_date + 2, now() - interval '1 day'),
  ('f0000001-0000-4000-8000-0000000000f1', 'f1000000-0000-4000-8000-0000000000f1', 'ffffffff-0000-4000-8000-00000000000f',
   2, to_char(current_date + 2, 'Dy'), 'easy', 5, 30, 360, null, false, current_date + 2, now() - interval '1 day');

select set_config('runsmart.coach_write', 'on', true);
insert into public.workouts (id, plan_id, auth_user_id, week, day, type, distance, duration, pace, notes,
                             completed, scheduled_date, updated_at,
                             source, locked, coach_id, coach_revision, athlete_change, athlete_changed_at) values
  ('b0000003-0000-4000-8000-0000000000b3', 'b1000000-0000-4000-8000-0000000000b1', 'bbbbbbbb-0000-4000-8000-00000000000b',
   2, to_char(current_date + 3, 'Dy'), 'tempo', 8, 45, 300, 'Coach tempo', false, current_date + 3, now() - interval '1 day',
   'coach', true, 'aaaaaaaa-0000-4000-8000-00000000000a', 1, 'skipped', now() - interval '1 day');
select set_config('runsmart.coach_write', 'off', true);

create function pg_temp.act_as(uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', uid, true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);
end $$;

create function pg_temp.act_as_anon() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claim.role', 'anon', true);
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

create function pg_temp.expect_text(actual text, expected text, label text) returns void
language plpgsql as $$
begin
  if actual is distinct from expected then
    raise exception 'FAIL: % was %, expected %', label, actual, expected;
  end if;
end $$;

create function pg_temp.expect_int(actual bigint, expected bigint, label text) returns void
language plpgsql as $$
begin
  if actual is distinct from expected then
    raise exception 'FAIL: % was %, expected %', label, actual, expected;
  end if;
end $$;

-- Every plans and workouts row of an athlete, with ctid. Run as the owner.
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
                            'target_distance', 10, 'training_days_per_week', 4,
                            'id', gen_random_uuid(), 'coach_published', true);
$$;

-- One workout per offset (days after p_start).
create function pg_temp.wjson(p_start date, p_offsets int[]) returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_object(
    'scheduled_date', p_start + d, 'type', 'easy', 'distance', 5 + d, 'duration', 30, 'pace', 360,
    'notes', ' AI day ' || d || ' ', 'intensity', 'easy', 'training_phase', 'base',
    'workout_structure', jsonb_build_object('steps', jsonb_build_array(jsonb_build_object('kind', 'run')))
  ) order by d)
  from unnest(p_offsets) d;
$$;

grant execute on function pg_temp.act_as(text), pg_temp.act_as_anon(),
  pg_temp.expect_error_msg(text, text, text, text), pg_temp.expect_text(text, text, text),
  pg_temp.expect_int(bigint, bigint, text), pg_temp.plan_json(text, date), pg_temp.wjson(date, int[])
  to authenticated, anon;

-- Shape ----------------------------------------------------------------------------------

do $$
declare
  f record;
  v_names text[];
begin
  if not (select relrowsecurity from pg_class where oid = 'public.coach_plan_versions'::regclass)
     or not (select relrowsecurity from pg_class where oid = 'public.coach_plan_version_workouts'::regclass)
     or not (select relrowsecurity from pg_class where oid = 'public.runtime_settings'::regclass)
     or not (select relrowsecurity from pg_class where oid = 'public.coach_ai_draft_usage'::regclass) then
    raise exception 'FAIL: RLS is off on an M7 table';
  end if;
  if (select count(*) from pg_policies where schemaname = 'public' and tablename = 'coach_plan_versions') <> 1
     or exists (select 1 from pg_policies where schemaname = 'public'
                and tablename in ('coach_plan_version_workouts', 'runtime_settings', 'coach_ai_draft_usage')) then
    raise exception 'FAIL: unexpected policies on the M7 tables (applied twice)';
  end if;
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'coach_plan_versions'
      and policyname = 'coach_plan_versions_select_own' and cmd = 'SELECT'
      and roles = array['authenticated']::name[]
      and position('coach_id = ( SELECT auth.uid()' in qual) > 0
      and position('is_active_coach_of(athlete_id)' in qual) > 0
  ) then
    raise exception 'FAIL: INV-1 the versions policy is not owner-coach select with an active link';
  end if;

  if not has_table_privilege('authenticated', 'public.coach_plan_versions', 'select')
     or has_table_privilege('authenticated', 'public.coach_plan_versions', 'insert')
     or has_table_privilege('authenticated', 'public.coach_plan_versions', 'update')
     or has_table_privilege('authenticated', 'public.coach_plan_versions', 'delete')
     or has_table_privilege('anon', 'public.coach_plan_versions', 'select') then
    raise exception 'FAIL: INV-1 client grants on coach_plan_versions';
  end if;
  for f in select unnest(array['public.coach_plan_version_workouts', 'public.runtime_settings',
                               'public.coach_ai_draft_usage']) as t loop
    if has_table_privilege('authenticated', f.t, 'select') or has_table_privilege('authenticated', f.t, 'insert')
       or has_table_privilege('authenticated', f.t, 'update') or has_table_privilege('authenticated', f.t, 'delete')
       or has_table_privilege('anon', f.t, 'select') then
      raise exception 'FAIL: a client has a grant on %', f.t;
    end if;
  end loop;

  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.workouts'::regclass and conname = 'workouts_published_version_id_fkey'
      and confrelid = 'public.coach_plan_versions'::regclass and confdeltype = 'n'
  ) then
    raise exception 'FAIL: workouts.published_version_id has no ON DELETE SET NULL foreign key';
  end if;
  if (select count(*) from pg_constraint
      where conrelid = 'public.workouts'::regclass and contype = 'f'
        and confrelid = 'public.coach_plan_versions'::regclass) <> 1 then
    raise exception 'FAIL: the workouts foreign key is duplicated after applying twice';
  end if;
  if not exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'coach_plan_versions_one_draft'
                 and indexdef like '%UNIQUE%' and indexdef like '%status = ''draft''%') then
    raise exception 'FAIL: no unique open-draft index';
  end if;

  for f in
    select unnest(array[
      'public.coach_ai_draft_quota()', 'public.coach_reserve_ai_draft_attempt()',
      'public.coach_get_plan_version(uuid)',
      'public.coach_get_open_draft(uuid)', 'public.coach_discard_plan_version(uuid)',
      'public.coach_save_ai_plan_draft(uuid,jsonb,jsonb)', 'public.coach_publish_plan_version(uuid,integer)'
    ])::regprocedure as fn
  loop
    if not exists (select 1 from pg_proc p where p.oid = f.fn and p.prosecdef
                   and p.proconfig @> array['search_path=""']) then
      raise exception 'FAIL: % is not security definer with search_path = ''''', f.fn;
    end if;
    if has_function_privilege('anon', f.fn, 'execute') or not has_function_privilege('authenticated', f.fn, 'execute') then
      raise exception 'FAIL: grants on %', f.fn;
    end if;
  end loop;
  for f in
    select unnest(array['public.coach_ai_draft_daily_cap()', 'public.end_coach_link(uuid,text)',
                        'public.purge_coach_data_for_deleted_account(uuid)'])::regprocedure as fn
  loop
    if has_function_privilege('authenticated', f.fn, 'execute') or has_function_privilege('anon', f.fn, 'execute') then
      raise exception 'FAIL: a client can call internal %', f.fn;
    end if;
  end loop;

  -- INV-1: every function a client can call that reads a version table. A new one
  -- fails here until it is added with its own athlete-denial case below.
  select array_agg(p.proname::text order by p.proname) into v_names
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and p.prosrc like '%coach_plan_version%'
    and has_function_privilege('authenticated', p.oid, 'execute');
  if v_names is distinct from array['coach_discard_plan_version', 'coach_get_open_draft',
                                    'coach_get_plan_version', 'coach_publish_plan_version',
                                    'coach_save_ai_plan_draft'] then
    raise exception 'FAIL: INV-1 functions granted to authenticated that read the version tables: %', v_names;
  end if;
  if exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace
             and p.proname = any(v_names) and p.prosrc not like '%v_uid uuid := auth.uid()%') then
    raise exception 'FAIL: INV-1 a version function does not bind the caller from auth.uid()';
  end if;

  if public.coach_ai_draft_daily_cap() <> 5 then
    raise exception 'FAIL: the default daily cap is not 5';
  end if;
end $$;

-- INV-2 and INV-4: an AI draft writes only the version tables ----------------------------

select set_config('test.snap_b', pg_temp.snapshot('bbbbbbbb-0000-4000-8000-00000000000b'), true);
select set_config('test.events', (select count(*) from public.coach_athlete_events)::text, true);

set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select public.coach_reserve_ai_draft_attempt();
select set_config('test.r1', public.coach_save_ai_plan_draft('bbbbbbbb-0000-4000-8000-00000000000b',
  pg_temp.plan_json('AI 10K', current_date - 1), pg_temp.wjson(current_date - 1, array[0, 1, 3, 5, 9]))::text, true);
reset role;

do $$
declare
  r jsonb := current_setting('test.r1')::jsonb;
  v record;
begin
  if pg_temp.snapshot('bbbbbbbb-0000-4000-8000-00000000000b') <> current_setting('test.snap_b') then
    raise exception 'FAIL: INV-2 a draft save changed the athlete''s plans or workouts';
  end if;
  if exists (select 1 from public.athlete_plan_update_queue where athlete_id = 'bbbbbbbb-0000-4000-8000-00000000000b') then
    raise exception 'FAIL: INV-4 a draft save queued a plan update';
  end if;
  if (select count(*) from public.coach_athlete_events) <> current_setting('test.events')::bigint then
    raise exception 'FAIL: INV-4 a draft save logged an event';
  end if;
  if exists (select 1 from public.workouts where published_version_id is not null) then
    raise exception 'FAIL: INV-4 a workout references a draft';
  end if;
  select * into v from public.coach_plan_versions where id = (r ->> 'version_id')::uuid;
  if v.status <> 'draft' or v.origin <> 'ai' or v.revision <> 1
     or v.coach_id <> 'aaaaaaaa-0000-4000-8000-00000000000a' or v.athlete_id <> 'bbbbbbbb-0000-4000-8000-00000000000b'
     or v.base_plan_id is distinct from 'b1000000-0000-4000-8000-0000000000b1'::uuid
     or v.plan_fields ->> 'title' <> 'AI 10K' or (v.plan_fields ->> 'total_weeks')::int <> 4
     or (v.plan_fields ->> 'end_date')::date <> current_date + 26
     or v.plan_fields ? 'id' or v.plan_fields ? 'coach_published' then
    raise exception 'FAIL: the saved draft row is wrong: %', to_jsonb(v);
  end if;
  if (r ->> 'workouts')::int <> 5 or (r ->> 'used')::int <> 1 or (r ->> 'limit')::int <> 5
     or (r ->> 'remaining')::int <> 4 or r ->> 'replaced_version_id' is not null then
    raise exception 'FAIL: save result %', r;
  end if;
  if (select count(*) from public.coach_plan_version_workouts where version_id = v.id) <> 5
     or not exists (select 1 from public.coach_plan_version_workouts
                    where version_id = v.id and scheduled_date = current_date + 8
                      and week = 2 and day = to_char(current_date + 8, 'Dy') and notes = 'AI day 9'
                      and workout_structure ? 'steps' and training_phase = 'base') then
    raise exception 'FAIL: the draft workouts are wrong';
  end if;
end $$;

-- One open draft: a second save replaces the first.
set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select public.coach_reserve_ai_draft_attempt();
select set_config('test.r2', public.coach_save_ai_plan_draft('bbbbbbbb-0000-4000-8000-00000000000b',
  pg_temp.plan_json('AI 10K', current_date - 1), pg_temp.wjson(current_date - 1, array[0, 1, 3, 5, 9]))::text, true);
select set_config('test.d2', current_setting('test.r2')::jsonb ->> 'version_id', true);
reset role;

do $$
declare
  r1 jsonb := current_setting('test.r1')::jsonb;
  r2 jsonb := current_setting('test.r2')::jsonb;
begin
  if r2 ->> 'replaced_version_id' is distinct from r1 ->> 'version_id' or (r2 ->> 'used')::int <> 2 then
    raise exception 'FAIL: the second save did not replace the first: %', r2;
  end if;
  if exists (select 1 from public.coach_plan_versions where id = (r1 ->> 'version_id')::uuid)
     or exists (select 1 from public.coach_plan_version_workouts where version_id = (r1 ->> 'version_id')::uuid) then
    raise exception 'FAIL: the replaced draft or its workouts remain';
  end if;
  if (select count(*) from public.coach_plan_versions
      where coach_id = 'aaaaaaaa-0000-4000-8000-00000000000a'
        and athlete_id = 'bbbbbbbb-0000-4000-8000-00000000000b' and status = 'draft') <> 1 then
    raise exception 'FAIL: more than one open draft';
  end if;
  if pg_temp.snapshot('bbbbbbbb-0000-4000-8000-00000000000b') <> current_setting('test.snap_b') then
    raise exception 'FAIL: INV-2 replacing a draft changed the athlete''s rows';
  end if;
end $$;

-- The coach reads the draft.
set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select pg_temp.expect_text(public.coach_get_open_draft('bbbbbbbb-0000-4000-8000-00000000000b')::text,
  current_setting('test.d2'), 'coach_get_open_draft for B');
select pg_temp.expect_text(public.coach_get_plan_version(current_setting('test.d2')::uuid) ->> 'status',
  'draft', 'coach_get_plan_version status');
select pg_temp.expect_text(public.coach_get_plan_version(current_setting('test.d2')::uuid) ->> 'id',
  current_setting('test.d2'), 'coach_get_plan_version id');
select pg_temp.expect_int(jsonb_array_length(public.coach_get_plan_version(current_setting('test.d2')::uuid) -> 'workouts'),
  5, 'coach_get_plan_version workouts');
select pg_temp.expect_int((select count(*) from public.coach_plan_versions
  where athlete_id = 'bbbbbbbb-0000-4000-8000-00000000000b'), 1, 'coach selects own version');
select pg_temp.expect_int((public.coach_ai_draft_quota() ->> 'used')::int, 2, 'quota used');

-- INV-1: the athlete, a stranger and another coach --------------------------------------

select pg_temp.act_as('bbbbbbbb-0000-4000-8000-00000000000b');
select pg_temp.expect_int((select count(*) from public.coach_plan_versions), 0, 'athlete selects versions');
select pg_temp.expect_error_msg('select count(*) from public.coach_plan_version_workouts', '42501', null,
  'athlete selects version workouts');
select pg_temp.expect_error_msg(
  $q$insert into public.coach_plan_versions (coach_id, athlete_id, origin)
     values ('aaaaaaaa-0000-4000-8000-00000000000a', 'bbbbbbbb-0000-4000-8000-00000000000b', 'coach')$q$,
  '42501', null, 'athlete inserts a version');
select pg_temp.expect_error_msg($q$update public.coach_plan_versions set status = 'published'$q$, '42501', null,
  'athlete updates versions');
select pg_temp.expect_error_msg($q$delete from public.coach_plan_versions$q$, '42501', null, 'athlete deletes versions');
select pg_temp.expect_error_msg(
  format('select public.coach_get_plan_version(%L::uuid)', current_setting('test.d2')),
  'P0002', 'version_not_found', 'athlete reads the draft');
select pg_temp.expect_text(public.coach_get_open_draft('bbbbbbbb-0000-4000-8000-00000000000b')::text, null,
  'athlete asks for their open draft');
select pg_temp.expect_text(public.coach_discard_plan_version(current_setting('test.d2')::uuid)::text, 'false',
  'athlete discards the draft');
select pg_temp.expect_error_msg(
  format('select public.coach_publish_plan_version(%L::uuid, 1)', current_setting('test.d2')),
  'P0002', 'version_not_found', 'athlete publishes the draft');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_ai_plan_draft('bbbbbbbb-0000-4000-8000-00000000000b',
     pg_temp.plan_json('Mine', current_date), pg_temp.wjson(current_date, array[0]))$q$,
  '42501', 'not_coach', 'athlete saves a draft for themselves');

select pg_temp.act_as('77777777-0000-4000-8000-000000000007');
select pg_temp.expect_int((select count(*) from public.coach_plan_versions), 0, 'stranger selects versions');
select pg_temp.expect_error_msg(
  format('select public.coach_get_plan_version(%L::uuid)', current_setting('test.d2')),
  'P0002', 'version_not_found', 'stranger reads the draft');
select pg_temp.expect_text(public.coach_get_open_draft('bbbbbbbb-0000-4000-8000-00000000000b')::text, null,
  'stranger asks for B''s draft');

select pg_temp.act_as('cccccccc-0000-4000-8000-00000000000c');
select pg_temp.expect_int((select count(*) from public.coach_plan_versions), 0, 'other coach selects versions');
select pg_temp.expect_error_msg(
  format('select public.coach_get_plan_version(%L::uuid)', current_setting('test.d2')),
  'P0002', 'version_not_found', 'other coach reads the draft');
select pg_temp.expect_text(public.coach_discard_plan_version(current_setting('test.d2')::uuid)::text, 'false',
  'other coach discards the draft');
select pg_temp.expect_error_msg(
  format('select public.coach_publish_plan_version(%L::uuid, 1)', current_setting('test.d2')),
  'P0002', 'version_not_found', 'other coach publishes the draft');
reset role;

set local role anon;
select pg_temp.act_as_anon();
select pg_temp.expect_error_msg('select count(*) from public.coach_plan_versions', '42501', null, 'anon selects versions');
select pg_temp.expect_error_msg(
  format('select public.coach_get_plan_version(%L::uuid)', current_setting('test.d2')),
  '42501', null, 'anon reads the draft');
reset role;

do $$
begin
  if not exists (select 1 from public.coach_plan_versions where id = current_setting('test.d2')::uuid and status = 'draft') then
    raise exception 'FAIL: a denied caller changed the draft';
  end if;
end $$;

-- Save errors: nothing is written ------------------------------------------------------------

set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_ai_plan_draft('66666666-0000-4000-8000-000000000006',
     pg_temp.plan_json('V', current_date), pg_temp.wjson(current_date, array[0]))$q$,
  'P0001', 'v2_unavailable', 'save for a 1.2.6 athlete');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_ai_plan_draft('dddddddd-0000-4000-8000-00000000000d',
     pg_temp.plan_json('R', current_date), pg_temp.wjson(current_date, array[0]))$q$,
  'P0001', 'link_inactive', 'save for a revoked athlete');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_ai_plan_draft('77777777-0000-4000-8000-000000000007',
     pg_temp.plan_json('X', current_date), pg_temp.wjson(current_date, array[0]))$q$,
  '42501', 'not_coach', 'save for a stranger');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_ai_plan_draft('bbbbbbbb-0000-4000-8000-00000000000b',
     pg_temp.plan_json('Bad', current_date),
     jsonb_build_array(jsonb_build_object('scheduled_date', current_date, 'type', 'easy', 'distance', 5,
       'workout_structure', '{"steps": "no"}'::jsonb)))$q$,
  '22023', 'invalid_structure', 'bad workout_structure');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_ai_plan_draft('bbbbbbbb-0000-4000-8000-00000000000b',
     pg_temp.plan_json('Bad', current_date),
     jsonb_build_array(jsonb_build_object('scheduled_date', current_date, 'type', 'jog', 'distance', 5)))$q$,
  '22023', 'invalid_workout', 'bad type');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_ai_plan_draft('bbbbbbbb-0000-4000-8000-00000000000b',
     pg_temp.plan_json('Bad', current_date),
     jsonb_build_array(jsonb_build_object('scheduled_date', current_date, 'type', 'easy', 'distance', 'far')))$q$,
  '22023', 'invalid_workout', 'distance not a number');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_ai_plan_draft('bbbbbbbb-0000-4000-8000-00000000000b',
     pg_temp.plan_json('Bad', current_date),
     jsonb_build_array(jsonb_build_object('scheduled_date', current_date, 'type', 'easy', 'distance', 5,
       'training_phase', 'sprint')))$q$,
  '22023', 'invalid_workout', 'bad training_phase');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_ai_plan_draft('bbbbbbbb-0000-4000-8000-00000000000b',
     pg_temp.plan_json('Bad', current_date), pg_temp.wjson(current_date, array[0]) || pg_temp.wjson(current_date, array[0]))$q$,
  '22023', 'invalid_workout', 'two workouts on one day');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_ai_plan_draft('bbbbbbbb-0000-4000-8000-00000000000b',
     pg_temp.plan_json('Bad', current_date), pg_temp.wjson(current_date, array[-1, 0]))$q$,
  '22023', 'invalid_workout', 'workout before the plan start');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_ai_plan_draft('bbbbbbbb-0000-4000-8000-00000000000b',
     pg_temp.plan_json('Bad', current_date), '[]'::jsonb)$q$,
  '22023', 'invalid_plan', 'no workouts');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_ai_plan_draft('bbbbbbbb-0000-4000-8000-00000000000b',
     '"plan"'::jsonb, pg_temp.wjson(current_date, array[0]))$q$,
  '22023', 'invalid_plan', 'plan not an object');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_ai_plan_draft('bbbbbbbb-0000-4000-8000-00000000000b',
     pg_temp.plan_json('  ', current_date), pg_temp.wjson(current_date, array[0]))$q$,
  '22023', 'invalid_plan', 'blank title');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_ai_plan_draft('bbbbbbbb-0000-4000-8000-00000000000b',
     pg_temp.plan_json('Old', current_date - 30), pg_temp.wjson(current_date - 30, array[0]))$q$,
  '22023', 'invalid_plan', 'start date a month ago');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_ai_plan_draft('bbbbbbbb-0000-4000-8000-00000000000b',
     jsonb_build_object('title', 'Long', 'start_date', current_date, 'total_weeks', 17,
                        'target_distance', 10, 'training_days_per_week', 4),
     pg_temp.wjson(current_date, array[0]))$q$,
  '22023', 'invalid_plan', 'plan longer than 16 weeks');
reset role;

-- coach_v2_ai off: ai_paused. coach_v2 off: v2_unavailable, and the reads close.
update public.runtime_flags set enabled = false where key = 'coach_v2_ai';
set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_ai_plan_draft('bbbbbbbb-0000-4000-8000-00000000000b',
     pg_temp.plan_json('Paused', current_date), pg_temp.wjson(current_date, array[0]))$q$,
  'P0001', 'ai_paused', 'save with coach_v2_ai off');
reset role;
update public.runtime_flags set enabled = true where key = 'coach_v2_ai';
update public.runtime_flags set enabled = false where key = 'coach_v2';
set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_ai_plan_draft('bbbbbbbb-0000-4000-8000-00000000000b',
     pg_temp.plan_json('Off', current_date), pg_temp.wjson(current_date, array[0]))$q$,
  'P0001', 'v2_unavailable', 'save with coach_v2 off');
select pg_temp.expect_error_msg(
  format('select public.coach_get_plan_version(%L::uuid)', current_setting('test.d2')),
  'P0001', 'v2_unavailable', 'read with coach_v2 off');
select pg_temp.expect_text(public.coach_get_open_draft('bbbbbbbb-0000-4000-8000-00000000000b')::text, null,
  'open draft with coach_v2 off');
select pg_temp.expect_error_msg(
  format('select public.coach_publish_plan_version(%L::uuid, 1)', current_setting('test.d2')),
  'P0001', 'v2_unavailable', 'publish with coach_v2 off');
reset role;
update public.runtime_flags set enabled = true where key = 'coach_v2';

do $$
begin
  if (select used from public.coach_ai_draft_usage where coach_id = 'aaaaaaaa-0000-4000-8000-00000000000a') <> 2
     or (select count(*) from public.coach_plan_versions) <> 1 then
    raise exception 'FAIL: a failed save wrote a version or counted against the cap';
  end if;
  if pg_temp.snapshot('bbbbbbbb-0000-4000-8000-00000000000b') <> current_setting('test.snap_b') then
    raise exception 'FAIL: a failed save changed the athlete''s rows';
  end if;
end $$;

-- Cap ------------------------------------------------------------------------------------------

update public.runtime_settings set value = 3 where key = 'coach_ai_draft_daily_cap';
set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select pg_temp.expect_text((public.coach_ai_draft_quota() - 'day')::text,
  '{"used": 2, "limit": 3, "remaining": 1}'::jsonb::text, 'quota before the last draft');
select public.coach_reserve_ai_draft_attempt();
select public.coach_save_ai_plan_draft('eeeeeeee-0000-4000-8000-00000000000e',
  pg_temp.plan_json('E plan', current_date), pg_temp.wjson(current_date, array[0, 2, 4]));
select pg_temp.expect_error_msg(
  $q$select public.coach_reserve_ai_draft_attempt()$q$,
  'P0001', 'ai_draft_cap_reached', 'reserve over the cap');
select pg_temp.expect_text((public.coach_ai_draft_quota() - 'day')::text,
  '{"used": 3, "limit": 3, "remaining": 0}'::jsonb::text, 'quota at the cap');
select pg_temp.act_as('cccccccc-0000-4000-8000-00000000000c');
select pg_temp.expect_text(public.coach_ai_draft_quota() ->> 'used', '0', 'another coach has their own count');
reset role;

do $$
begin
  if exists (select 1 from public.coach_plan_versions where athlete_id = 'ffffffff-0000-4000-8000-00000000000f') then
    raise exception 'FAIL: a save over the cap wrote a draft';
  end if;
end $$;
update public.runtime_settings set value = 50 where key = 'coach_ai_draft_daily_cap';

-- Discard -------------------------------------------------------------------------------------

set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select set_config('test.df', public.coach_save_ai_plan_draft('ffffffff-0000-4000-8000-00000000000f',
  pg_temp.plan_json('F plan', current_date), pg_temp.wjson(current_date, array[0, 1]))->>'version_id', true);
select pg_temp.expect_text(public.coach_discard_plan_version(current_setting('test.df')::uuid)::text, 'true', 'discard F draft');
select pg_temp.expect_text(public.coach_discard_plan_version(current_setting('test.df')::uuid)::text, 'false', 'discard again');
reset role;
do $$
begin
  if exists (select 1 from public.coach_plan_versions where id = current_setting('test.df')::uuid)
     or exists (select 1 from public.coach_plan_version_workouts where version_id = current_setting('test.df')::uuid) then
    raise exception 'FAIL: discard left the draft or its workouts';
  end if;
end $$;

-- Publish errors --------------------------------------------------------------------------------

-- Drafts written by the owner for the cases the save RPC refuses.
insert into public.coach_plan_versions (id, coach_id, athlete_id, origin, plan_fields) values
  ('c7000000-0000-4000-8000-0000000000d0', 'aaaaaaaa-0000-4000-8000-00000000000a', 'dddddddd-0000-4000-8000-00000000000d', 'coach',
   jsonb_build_object('title', 'R', 'start_date', current_date, 'end_date', current_date + 6, 'total_weeks', 1)),
  ('c7000000-0000-4000-8000-000000000060', 'aaaaaaaa-0000-4000-8000-00000000000a', '66666666-0000-4000-8000-000000000006', 'coach',
   jsonb_build_object('title', 'V', 'start_date', current_date, 'end_date', current_date + 6, 'total_weeks', 1)),
  ('c7000000-0000-4000-8000-000000000014', 'aaaaaaaa-0000-4000-8000-00000000000a', '14141414-0000-4000-8000-000000000014', 'coach',
   jsonb_build_object('title', 'K', 'start_date', current_date - 5, 'end_date', current_date - 1, 'total_weeks', 1));
insert into public.coach_plan_version_workouts (version_id, week, day, scheduled_date, type, distance) values
  ('c7000000-0000-4000-8000-0000000000d0', 1, to_char(current_date + 1, 'Dy'), current_date + 1, 'easy', 5),
  ('c7000000-0000-4000-8000-000000000060', 1, to_char(current_date + 1, 'Dy'), current_date + 1, 'easy', 5),
  ('c7000000-0000-4000-8000-000000000014', 1, to_char(current_date - 3, 'Dy'), current_date - 3, 'easy', 5);

set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select pg_temp.expect_error_msg(
  format('select public.coach_publish_plan_version(%L::uuid, 2)', current_setting('test.d2')),
  '40001', 'edit_conflict', 'publish with a stale revision');
select pg_temp.expect_error_msg(
  format('select public.coach_publish_plan_version(%L::uuid, null)', current_setting('test.d2')),
  '40001', 'edit_conflict', 'publish with no revision');
select pg_temp.expect_error_msg(
  $q$select public.coach_publish_plan_version('c7000000-0000-4000-8000-0000000000d0', 1)$q$,
  'P0001', 'link_inactive', 'publish for a revoked athlete');
select pg_temp.expect_error_msg(
  $q$select public.coach_publish_plan_version('c7000000-0000-4000-8000-000000000060', 1)$q$,
  'P0001', 'v2_unavailable', 'publish for a 1.2.6 athlete');
select pg_temp.expect_error_msg(
  $q$select public.coach_publish_plan_version('c7000000-0000-4000-8000-000000000014', 1)$q$,
  '22023', 'version_empty', 'publish with only past workouts');
reset role;
delete from public.coach_plan_versions where id = 'c7000000-0000-4000-8000-000000000014';

-- INV-3: a failure mid-publish changes nothing -------------------------------------------------

insert into public.athlete_plan_update_queue (athlete_id, coach_id, change_count, changes)
values ('bbbbbbbb-0000-4000-8000-00000000000b', 'aaaaaaaa-0000-4000-8000-00000000000a', 1,
        '[{"action": "update"}]'::jsonb);
select set_config('test.snap_b', pg_temp.snapshot('bbbbbbbb-0000-4000-8000-00000000000b'), true);

create function public.test_kill_mid_publish() returns trigger language plpgsql as $$
begin
  if new.published_version_id is not null and new.scheduled_date = current_date + 8 then
    raise exception 'killed mid publish';
  end if;
  return new;
end $$;
create trigger test_kill_mid_publish before insert on public.workouts
  for each row execute function public.test_kill_mid_publish();

set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select pg_temp.expect_error_msg(
  format('select public.coach_publish_plan_version(%L::uuid, 1)', current_setting('test.d2')),
  'P0001', 'killed mid publish', 'publish killed on its third workout');
reset role;

drop trigger test_kill_mid_publish on public.workouts;
drop function public.test_kill_mid_publish();

do $$
begin
  if pg_temp.snapshot('bbbbbbbb-0000-4000-8000-00000000000b') <> current_setting('test.snap_b') then
    raise exception 'FAIL: INV-3 a failed publish left a change in the athlete''s plans or workouts';
  end if;
  if not exists (select 1 from public.coach_plan_versions
                 where id = current_setting('test.d2')::uuid and status = 'draft' and revision = 1 and published_at is null)
     or not exists (select 1 from public.athlete_plan_update_queue where athlete_id = 'bbbbbbbb-0000-4000-8000-00000000000b') then
    raise exception 'FAIL: INV-3 a failed publish changed the draft or the queue';
  end if;
end $$;

-- First publish ------------------------------------------------------------------------------------

select set_config('test.old_rows', (
  select md5(string_agg(w.ctid::text || w::text, '|' order by w.id))
  from public.workouts w where w.plan_id = 'b1000000-0000-4000-8000-0000000000b1'), true);

set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select set_config('test.p1', public.coach_publish_plan_version(current_setting('test.d2')::uuid, 1)::text, true);
reset role;

do $$
declare
  r jsonb := current_setting('test.p1')::jsonb;
  v_plan uuid := (r ->> 'plan_id')::uuid;
begin
  if (r ->> 'written')::int <> 3 or (r ->> 'skipped_past')::int <> 1 or (r ->> 'skipped_completed')::int <> 1
     or (r ->> 'replaced')::int <> 3 or (r ->> 'replaced_athlete_changed')::int <> 1
     or (r ->> 'kept_completed')::int <> 1 or not (r ->> 'plan_created')::boolean
     or (r ->> 'revision')::int <> 2 or not (r ->> 'queue_cleared')::boolean
     or r ->> 'archived_version_id' is not null or (r ->> 'from_date')::date <> current_date
     or r ->> 'version_id' <> current_setting('test.d2') then
    raise exception 'FAIL: first publish summary %', r;
  end if;
  if (select count(*) from public.plans where auth_user_id = 'bbbbbbbb-0000-4000-8000-00000000000b' and is_active) <> 1
     or not exists (select 1 from public.plans
                    where id = v_plan and is_active and coach_published
                      and coach_id = 'aaaaaaaa-0000-4000-8000-00000000000a'
                      and profile_id = 'bbbbbbbb-0000-4000-8000-00000000000b'
                      and title = 'AI 10K' and start_date = current_date - 1 and end_date = current_date + 26
                      and total_weeks = 4 and target_distance = 10 and training_days_per_week = 4)
     or not exists (select 1 from public.plans
                    where id = 'b1000000-0000-4000-8000-0000000000b1' and not is_active and not coach_published) then
    raise exception 'FAIL: first publish did not create the coach plan and deactivate the AI plan';
  end if;
  if (select md5(string_agg(w.ctid::text || w::text, '|' order by w.id))
      from public.workouts w where w.plan_id = 'b1000000-0000-4000-8000-0000000000b1')
     <> current_setting('test.old_rows') then
    raise exception 'FAIL: first publish touched a row of the old plan';
  end if;
  if (select count(*) from public.workouts where plan_id = v_plan) <> 3
     or exists (select 1 from public.workouts
                where plan_id = v_plan
                  and not (locked and source = 'coach' and coach_id = 'aaaaaaaa-0000-4000-8000-00000000000a'
                           and coach_revision = 1 and not completed and not coach_edited
                           and published_version_id = current_setting('test.d2')::uuid
                           and auth_user_id = 'bbbbbbbb-0000-4000-8000-00000000000b'))
     or (select array_agg(scheduled_date order by scheduled_date) from public.workouts where plan_id = v_plan)
        <> array[current_date, current_date + 2, current_date + 8]
     or not exists (select 1 from public.workouts where plan_id = v_plan and scheduled_date = current_date + 8
                    and week = 2 and day = to_char(current_date + 8, 'Dy') and notes = 'AI day 9'
                    and workout_structure ? 'steps' and intensity = 'easy' and training_phase = 'base') then
    raise exception 'FAIL: first publish wrote the wrong workouts';
  end if;
  if not exists (select 1 from public.coach_plan_versions
                 where id = current_setting('test.d2')::uuid and status = 'published'
                   and published_at is not null and revision = 2) then
    raise exception 'FAIL: the version is not published at revision 2';
  end if;
  if exists (select 1 from public.athlete_plan_update_queue where athlete_id = 'bbbbbbbb-0000-4000-8000-00000000000b') then
    raise exception 'FAIL: publish left the pending queue row';
  end if;
  perform set_config('test.plan_p', v_plan::text, true);
end $$;

-- The athlete sees the published rows, cannot drop the plan, still sees no version.
set local role authenticated;
select pg_temp.act_as('bbbbbbbb-0000-4000-8000-00000000000b');
select pg_temp.expect_int((select count(*) from public.workouts w join public.plans p on p.id = w.plan_id
  where p.is_active), 3, 'athlete reads the published workouts');
select pg_temp.expect_error_msg(
  format('update public.plans set is_active = false where id = %L', current_setting('test.plan_p')),
  'P0001', 'plan_locked_by_coach', 'athlete deactivates the published plan');
select pg_temp.expect_int((select count(*) from public.coach_plan_versions), 0, 'athlete selects versions after publish');
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select pg_temp.expect_text(public.coach_get_open_draft('bbbbbbbb-0000-4000-8000-00000000000b')::text, null,
  'no open draft after publish');
select pg_temp.expect_error_msg(
  format('select public.coach_publish_plan_version(%L::uuid, 2)', current_setting('test.d2')),
  'P0001', 'version_not_draft', 'publish a published version');
select pg_temp.expect_error_msg(
  format('select public.coach_discard_plan_version(%L::uuid)', current_setting('test.d2')),
  'P0001', 'version_not_draft', 'discard a published version');
reset role;

-- Second publish into the same plan -------------------------------------------------------------

-- A past row and a completed future row on the published plan.
select set_config('runsmart.coach_write', 'on', true);
insert into public.workouts (id, plan_id, auth_user_id, week, day, type, distance, completed, scheduled_date,
                             source, locked, coach_id, coach_revision, published_version_id) values
  ('b9000001-0000-4000-8000-0000000000b9', current_setting('test.plan_p')::uuid, 'bbbbbbbb-0000-4000-8000-00000000000b',
   1, to_char(current_date - 1, 'Dy'), 'easy', 3, false, current_date - 1,
   'coach', true, 'aaaaaaaa-0000-4000-8000-00000000000a', 1, current_setting('test.d2')::uuid),
  ('b9000002-0000-4000-8000-0000000000b9', current_setting('test.plan_p')::uuid, 'bbbbbbbb-0000-4000-8000-00000000000b',
   1, to_char(current_date + 5, 'Dy'), 'tempo', 7, true, current_date + 5,
   'coach', true, 'aaaaaaaa-0000-4000-8000-00000000000a', 1, current_setting('test.d2')::uuid);
select set_config('runsmart.coach_write', 'off', true);
select set_config('test.keep_rows', (
  select md5(string_agg(w.ctid::text || w::text, '|' order by w.id)) from public.workouts w
  where w.id in ('b9000001-0000-4000-8000-0000000000b9', 'b9000002-0000-4000-8000-0000000000b9')), true);

set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select set_config('test.d3', public.coach_save_ai_plan_draft('bbbbbbbb-0000-4000-8000-00000000000b',
  pg_temp.plan_json('AI 10K v2', current_date), pg_temp.wjson(current_date, array[0, 5, 6, 8]))->>'version_id', true);
select set_config('test.p2', public.coach_publish_plan_version(current_setting('test.d3')::uuid, 1)::text, true);
reset role;

do $$
declare
  r jsonb := current_setting('test.p2')::jsonb;
  v_plan uuid := current_setting('test.plan_p')::uuid;
begin
  if (r ->> 'plan_created')::boolean or (r ->> 'plan_id')::uuid <> v_plan
     or (r ->> 'written')::int <> 3 or (r ->> 'skipped_completed')::int <> 1 or (r ->> 'skipped_past')::int <> 0
     or (r ->> 'replaced')::int <> 3 or (r ->> 'replaced_athlete_changed')::int <> 0
     or (r ->> 'kept_completed')::int <> 1
     or r ->> 'archived_version_id' is distinct from current_setting('test.d2') then
    raise exception 'FAIL: second publish summary %', r;
  end if;
  if (select md5(string_agg(w.ctid::text || w::text, '|' order by w.id)) from public.workouts w
      where w.id in ('b9000001-0000-4000-8000-0000000000b9', 'b9000002-0000-4000-8000-0000000000b9'))
     <> current_setting('test.keep_rows') then
    raise exception 'FAIL: second publish touched a past or completed row';
  end if;
  if (select count(*) from public.workouts where plan_id = v_plan) <> 5
     or (select count(*) from public.workouts where plan_id = v_plan
         and published_version_id = current_setting('test.d3')::uuid) <> 3
     or (select array_agg(scheduled_date order by scheduled_date) from public.workouts
         where plan_id = v_plan and published_version_id = current_setting('test.d3')::uuid)
        <> array[current_date, current_date + 6, current_date + 8] then
    raise exception 'FAIL: second publish wrote the wrong rows';
  end if;
  if not exists (select 1 from public.plans where id = v_plan and is_active and coach_published
                 and title = 'AI 10K v2' and start_date = current_date) then
    raise exception 'FAIL: second publish did not update the plan fields';
  end if;
  if (select status from public.coach_plan_versions where id = current_setting('test.d2')::uuid) <> 'archived'
     or (select status from public.coach_plan_versions where id = current_setting('test.d3')::uuid) <> 'published'
     or (select count(*) from public.coach_plan_versions
         where athlete_id = 'bbbbbbbb-0000-4000-8000-00000000000b' and status = 'published') <> 1 then
    raise exception 'FAIL: second publish did not archive the previous version';
  end if;
end $$;

-- AC9: link end deletes the drafts (C7.11 parity on the drafts tables) ------------------------

set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select set_config('test.db', public.coach_save_ai_plan_draft('bbbbbbbb-0000-4000-8000-00000000000b',
  pg_temp.plan_json('B next', current_date), pg_temp.wjson(current_date, array[1, 2]))->>'version_id', true);
select set_config('test.df', public.coach_save_ai_plan_draft('ffffffff-0000-4000-8000-00000000000f',
  pg_temp.plan_json('F plan', current_date), pg_temp.wjson(current_date, array[0, 1]))->>'version_id', true);
select set_config('test.de', public.coach_get_open_draft('eeeeeeee-0000-4000-8000-00000000000e')::text, true);
select public.coach_save_ai_plan_draft('14141414-0000-4000-8000-000000000014',
  pg_temp.plan_json('K plan', current_date), pg_temp.wjson(current_date, array[0]));
select pg_temp.act_as('cccccccc-0000-4000-8000-00000000000c');
select public.coach_save_ai_plan_draft('88888888-0000-4000-8000-000000000008',
  pg_temp.plan_json('W plan', current_date), pg_temp.wjson(current_date, array[0, 3]));
reset role;

do $$
begin
  if (select count(*) from public.coach_plan_versions v
      join public.coach_plan_version_workouts w on w.version_id = v.id
      where v.id in (current_setting('test.db')::uuid, current_setting('test.de')::uuid, current_setting('test.df')::uuid)) = 0
     or current_setting('test.de') = '' then
    raise exception 'FAIL: AC9 baseline drafts missing';
  end if;
end $$;

set local role authenticated;
select pg_temp.act_as('eeeeeeee-0000-4000-8000-00000000000e');
select public.leave_coach('11111111-0000-4000-8000-0000000000e0');
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select pg_temp.expect_text(public.coach_remove_athlete('ffffffff-0000-4000-8000-00000000000f'), 'removed', 'Dana removes F');
select pg_temp.expect_text(public.coach_remove_athlete('bbbbbbbb-0000-4000-8000-00000000000b'), 'removed', 'Dana removes B');
-- Parity: no coach read returns a version of an ended athlete.
select pg_temp.expect_int((select count(*) from public.coach_plan_versions
  where athlete_id in ('bbbbbbbb-0000-4000-8000-00000000000b', 'eeeeeeee-0000-4000-8000-00000000000e',
                       'ffffffff-0000-4000-8000-00000000000f')), 0, 'coach selects ended athletes'' versions');
select pg_temp.expect_text(public.coach_get_open_draft('bbbbbbbb-0000-4000-8000-00000000000b')::text, null, 'open draft B after removal');
select pg_temp.expect_text(public.coach_get_open_draft('eeeeeeee-0000-4000-8000-00000000000e')::text, null, 'open draft E after leave');
select pg_temp.expect_text(public.coach_get_open_draft('ffffffff-0000-4000-8000-00000000000f')::text, null, 'open draft F after removal');
select pg_temp.expect_error_msg(
  format('select public.coach_get_plan_version(%L::uuid)', current_setting('test.d3')),
  'P0002', 'version_not_found', 'read the published version after removal');
select pg_temp.expect_error_msg(
  format('select public.coach_get_plan_version(%L::uuid)', current_setting('test.d2')),
  'P0002', 'version_not_found', 'read the archived version after removal');
select pg_temp.expect_error_msg(
  format('select public.coach_publish_plan_version(%L::uuid, 1)', current_setting('test.db')),
  'P0002', 'version_not_found', 'publish a draft deleted at link end');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_ai_plan_draft('bbbbbbbb-0000-4000-8000-00000000000b',
     pg_temp.plan_json('Late', current_date), pg_temp.wjson(current_date, array[0]))$q$,
  'P0001', 'link_inactive', 'save after removal');
reset role;

do $$
begin
  if exists (select 1 from public.coach_plan_versions
             where coach_id = 'aaaaaaaa-0000-4000-8000-00000000000a' and status = 'draft'
               and athlete_id in ('bbbbbbbb-0000-4000-8000-00000000000b', 'eeeeeeee-0000-4000-8000-00000000000e',
                                  'ffffffff-0000-4000-8000-00000000000f'))
     or exists (select 1 from public.coach_plan_version_workouts
                where version_id in (current_setting('test.db')::uuid, current_setting('test.de')::uuid,
                                     current_setting('test.df')::uuid)) then
    raise exception 'FAIL: AC9 link end left a draft or its workouts';
  end if;
  if (select count(*) from public.coach_plan_versions
      where athlete_id = 'bbbbbbbb-0000-4000-8000-00000000000b' and status in ('published', 'archived')) <> 2 then
    raise exception 'FAIL: AC9 link end deleted a published or archived version';
  end if;
  if not exists (select 1 from public.coach_plan_versions
                 where athlete_id = '14141414-0000-4000-8000-000000000014' and status = 'draft')
     or not exists (select 1 from public.coach_plan_versions
                    where athlete_id = '88888888-0000-4000-8000-000000000008' and status = 'draft') then
    raise exception 'FAIL: AC9 link end deleted another pair''s draft';
  end if;
  if exists (select 1 from public.plans where auth_user_id = 'bbbbbbbb-0000-4000-8000-00000000000b' and coach_published) then
    raise exception 'FAIL: M6b lock release did not run with the M7 end_coach_link';
  end if;
end $$;

-- Account deletion ----------------------------------------------------------------------------

-- Stub M9 tables when this suite runs without M9, so the guarded broadcast
-- deletes in purge_coach_data_for_deleted_account are exercised.
do $$
begin
  if to_regclass('public.coach_broadcasts') is null then
    create table public.coach_broadcasts (
      id uuid primary key default gen_random_uuid(),
      coach_id uuid not null,
      text text not null
    );
  end if;
  if to_regclass('public.coach_broadcast_reads') is null then
    create table public.coach_broadcast_reads (
      broadcast_id uuid not null,
      athlete_id uuid not null,
      primary key (broadcast_id, athlete_id)
    );
  end if;
  insert into public.coach_broadcasts (id, coach_id, text) values
    ('b1000000-0000-4000-8000-0000000000b1', 'aaaaaaaa-0000-4000-8000-00000000000a', 'purge stub');
  insert into public.coach_broadcast_reads (broadcast_id, athlete_id) values
    ('b1000000-0000-4000-8000-0000000000b1', 'bbbbbbbb-0000-4000-8000-00000000000b');
end $$;

select public.purge_coach_data_for_deleted_account('cccccccc-0000-4000-8000-00000000000c');
select public.purge_coach_data_for_deleted_account('14141414-0000-4000-8000-000000000014');
select public.purge_coach_data_for_deleted_account('bbbbbbbb-0000-4000-8000-00000000000b');
do $$
begin
  if exists (select 1 from public.coach_plan_versions where coach_id = 'cccccccc-0000-4000-8000-00000000000c')
     or exists (select 1 from public.coach_ai_draft_usage where coach_id = 'cccccccc-0000-4000-8000-00000000000c') then
    raise exception 'FAIL: purge as coach left versions or usage rows';
  end if;
  if exists (select 1 from public.coach_plan_versions
             where athlete_id in ('14141414-0000-4000-8000-000000000014', 'bbbbbbbb-0000-4000-8000-00000000000b')) then
    raise exception 'FAIL: purge as athlete left versions';
  end if;
  if exists (select 1 from public.coach_broadcast_reads where athlete_id = 'bbbbbbbb-0000-4000-8000-00000000000b') then
    raise exception 'FAIL: purge as athlete left a broadcast read';
  end if;
  if (select count(*) from public.workouts where plan_id = current_setting('test.plan_p')::uuid) <> 5
     or exists (select 1 from public.workouts where published_version_id is not null) then
    raise exception 'FAIL: purging a published version did not null published_version_id on its rows';
  end if;
end $$;
select public.purge_coach_data_for_deleted_account('aaaaaaaa-0000-4000-8000-00000000000a');
do $$
begin
  if exists (select 1 from public.coach_plan_versions) or exists (select 1 from public.coach_plan_version_workouts)
     or exists (select 1 from public.coach_ai_draft_usage)
     or exists (select 1 from public.coach_broadcasts)
     or exists (select 1 from public.coach_broadcast_reads) then
    raise exception 'FAIL: purge as coach A left plan versions, usage or broadcasts';
  end if;
end $$;

do $$ begin raise notice 'coach_plan_versions: PASS'; end $$;

rollback;
