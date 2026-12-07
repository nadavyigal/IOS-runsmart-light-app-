-- Test for 20261207120000_athlete_add_own_workout.sql (atomic own-workout add,
-- follow-up to P4.6 #294).
--
-- Proves:
--   * Statuses: 'saved' on an empty day (new unlocked AI row with week, day,
--     owner and trimmed notes); 'saved' on a day whose only row is an unlocked
--     rest row (filled in place, same id, old duration / pace / structure /
--     intensity cleared, null duration and pace when not given); 'date_taken' on
--     a day with a workout, on a locked coach rest row (unchanged), on a
--     completed rest row (unchanged), and on a day with two rows; 'no_plan' for an unknown or inactive plan; 'not_owner' for
--     another user's plan, also a legacy one with a null auth_user_id (nothing written).
--   * Bad input raises invalid_workout (22023); anon cannot execute (42501).
--   * A day before the runner's today raises workout_not_editable (P0001) and
--     writes nothing, also on an unlocked rest row; today is saved.
--   * The trigger: the insert arrives as source='ai', locked=false,
--     coach_revision=0 even though the function is security definer.
-- The two-connection race against coach_create_workout is in
-- athlete_add_own_workout_race.sh.
--
-- Raises on the first failure; prints "athlete_add_own_workout: PASS" otherwise.
-- Inserts auth.users rows. Refuses to run if auth.users is not empty, so it can
-- only run on a blank throwaway Postgres (supabase/postgres image), never production.
--
-- Run (CI's matrix row lists the same files):
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/coach_workout_locks_fixture.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261114210000_coach_role_and_invites.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261115091000_coach_athlete_links.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261115194500_leave_coach.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261114130000_runs_workout_link.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261117120000_complete_run_workout.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261117164500_coach_read_rpcs.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261121100000_coach_v2_gate.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261122100000_push_tokens_and_prefs.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261127100000_coach_workout_locks.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261207120000_athlete_add_own_workout.sql   (twice)
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/athlete_add_own_workout.sql

begin;

do $$
begin
  if exists (select 1 from auth.users) then
    raise exception 'athlete_add_own_workout.sql refused: auth.users is not empty. Run it only on a blank throwaway Postgres.';
  end if;
end $$;

-- Users: A coaches B (v2, TestFlight). S is a solo user.
insert into auth.users (id, email, aud, role) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'coach-a@example.com', 'authenticated', 'authenticated'),
  ('bbbbbbbb-0000-4000-8000-00000000000b', 'athlete-b@example.com', 'authenticated', 'authenticated'),
  ('55555555-0000-4000-8000-000000000005', 'solo-s@example.com', 'authenticated', 'authenticated');

insert into public.coach_profiles (user_id, display_name) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'Dana');

insert into public.coach_athlete_links (coach_id, athlete_id, status, consented_at) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'bbbbbbbb-0000-4000-8000-00000000000b', 'active', now());

insert into public.client_capabilities (user_id, coach_v2, channel) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', true, 'testflight'),
  ('bbbbbbbb-0000-4000-8000-00000000000b', true, 'testflight');

-- Plans: B and S each have one active plan that started a week ago; S also has
-- an older, inactive plan.
insert into public.plans (id, profile_id, auth_user_id, title, start_date, end_date, is_active) values
  ('b1000000-0000-4000-8000-0000000000b1', 'bbbbbbbb-0000-4000-8000-00000000000b', 'bbbbbbbb-0000-4000-8000-00000000000b',
   'B plan', current_date - 7, current_date + 60, true),
  ('51000000-0000-4000-8000-000000000051', '55555555-0000-4000-8000-000000000005', '55555555-0000-4000-8000-000000000005',
   'S plan', current_date - 7, current_date + 60, true),
  ('52000000-0000-4000-8000-000000000052', '55555555-0000-4000-8000-000000000005', '55555555-0000-4000-8000-000000000005',
   'S old plan', current_date - 90, current_date - 10, false),
  ('b2000000-0000-4000-8000-0000000000b2', 'bbbbbbbb-0000-4000-8000-00000000000b', null,
   'B legacy plan', current_date - 7, current_date + 60, true);

-- B's rows: an AI easy run on +2, a Flex Week rest day on +3 that still carries a
-- prescription, and a rest plus an easy run both on +6.
insert into public.workouts (id, plan_id, auth_user_id, week, day, type, distance, duration, pace, notes,
                             workout_structure, intensity, completed, scheduled_date) values
  ('b0000001-0000-4000-8000-0000000000b1', 'b1000000-0000-4000-8000-0000000000b1', 'bbbbbbbb-0000-4000-8000-00000000000b',
   2, to_char(current_date + 2, 'Dy'), 'easy', 5, 30, 360, 'AI easy', null, null, false, current_date + 2),
  ('b0000002-0000-4000-8000-0000000000b2', 'b1000000-0000-4000-8000-0000000000b1', 'bbbbbbbb-0000-4000-8000-00000000000b',
   2, to_char(current_date + 3, 'Dy'), 'rest', 0, 20, 400, 'Flex rest',
   '{"steps":[{"type":"rest"}]}'::jsonb, 'easy', false, current_date + 3),
  ('b0000003-0000-4000-8000-0000000000b3', 'b1000000-0000-4000-8000-0000000000b1', 'bbbbbbbb-0000-4000-8000-00000000000b',
   2, to_char(current_date + 6, 'Dy'), 'rest', 0, null, null, null, null, null, false, current_date + 6),
  ('b0000004-0000-4000-8000-0000000000b4', 'b1000000-0000-4000-8000-0000000000b1', 'bbbbbbbb-0000-4000-8000-00000000000b',
   2, to_char(current_date + 6, 'Dy'), 'easy', 4, null, null, null, null, null, false, current_date + 6);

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
  raise exception 'FAIL: % succeeded but should have failed with %', label, expected_message;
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

grant execute on function pg_temp.act_as(text), pg_temp.act_as_anon(),
  pg_temp.expect_error_msg(text, text, text, text), pg_temp.expect_text(text, text, text)
  to authenticated, anon;

-- Applied twice: exactly one function with this signature.
do $$
begin
  if (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'public' and p.proname = 'athlete_add_own_workout') <> 1 then
    raise exception 'FAIL: athlete_add_own_workout is missing or duplicated after applying twice';
  end if;
end $$;

-- anon cannot execute ---------------------------------------------------------------
set local role anon;
select pg_temp.act_as_anon();
select pg_temp.expect_error_msg(
  $q$select public.athlete_add_own_workout('b1000000-0000-4000-8000-0000000000b1', current_date + 5, 'easy', 5)$q$,
  '42501', null, 'anon cannot execute athlete_add_own_workout');
reset role;

-- no_plan and not_owner -------------------------------------------------------------
set local role authenticated;
select pg_temp.act_as('55555555-0000-4000-8000-000000000005');
select pg_temp.expect_text(
  public.athlete_add_own_workout('99999999-0000-4000-8000-000000000099', current_date + 5, 'easy', 5),
  'no_plan', 'unknown plan');
select pg_temp.expect_text(
  public.athlete_add_own_workout('52000000-0000-4000-8000-000000000052', current_date + 5, 'easy', 5),
  'no_plan', 'inactive plan');
select pg_temp.expect_text(
  public.athlete_add_own_workout('b1000000-0000-4000-8000-0000000000b1', current_date + 5, 'easy', 5),
  'not_owner', 'another user''s plan');
select pg_temp.expect_text(
  public.athlete_add_own_workout('b2000000-0000-4000-8000-0000000000b2', current_date + 5, 'easy', 5),
  'not_owner', 'another user''s legacy plan (null auth_user_id)');
reset role;
do $$
begin
  if (select count(*) from public.workouts) <> 4 then
    raise exception 'FAIL: no_plan / not_owner wrote a row';
  end if;
end $$;

-- Bad input raises ------------------------------------------------------------------
set local role authenticated;
select pg_temp.act_as('bbbbbbbb-0000-4000-8000-00000000000b');
select pg_temp.expect_error_msg(
  $q$select public.athlete_add_own_workout('b1000000-0000-4000-8000-0000000000b1', current_date + 5, 'jog', 5)$q$,
  '22023', 'invalid_workout', 'unknown type');
select pg_temp.expect_error_msg(
  $q$select public.athlete_add_own_workout('b1000000-0000-4000-8000-0000000000b1', current_date + 5, 'easy', -1)$q$,
  '22023', 'invalid_workout', 'negative distance');
select pg_temp.expect_error_msg(
  $q$select public.athlete_add_own_workout('b1000000-0000-4000-8000-0000000000b1', null, 'easy', 5)$q$,
  '22023', 'invalid_workout', 'null date');

-- saved: empty day --------------------------------------------------------------------
select pg_temp.expect_text(
  public.athlete_add_own_workout('b1000000-0000-4000-8000-0000000000b1', current_date + 5, 'tempo', 8, 45, 300, '  own tempo  '),
  'saved', 'empty day');
-- Blank notes become null; duration and pace may be left out.
select pg_temp.expect_text(
  public.athlete_add_own_workout('b1000000-0000-4000-8000-0000000000b1', current_date + 9, 'long', 14, null, null, '   '),
  'saved', 'empty day without notes');
reset role;
do $$
declare
  w record;
begin
  select * into w from public.workouts
  where plan_id = 'b1000000-0000-4000-8000-0000000000b1' and scheduled_date = current_date + 5;
  if not found then
    raise exception 'FAIL: saved on an empty day wrote no row';
  end if;
  if w.auth_user_id is distinct from 'bbbbbbbb-0000-4000-8000-00000000000b' or w.type is distinct from 'tempo'
     or w.distance is distinct from 8 or w.duration is distinct from 45 or w.pace is distinct from 300
     or w.notes is distinct from 'own tempo' or w.completed is not false
     or w.workout_structure is not null or w.intensity is not null then
    raise exception 'FAIL: the new row has the wrong fields: % % % % %', w.type, w.distance, w.duration, w.pace, w.notes;
  end if;
  -- start_date is current_date - 7, so +5 is day 12: week 2.
  if w.week <> 2 or w.day <> to_char(current_date + 5, 'Dy') then
    raise exception 'FAIL: week/day were % / %, expected 2 / %', w.week, w.day, to_char(current_date + 5, 'Dy');
  end if;
  if w.source <> 'ai' or w.locked or w.coach_id is not null or w.coach_revision <> 0 then
    raise exception 'FAIL: the own insert did not arrive as an unlocked AI row';
  end if;

  select * into w from public.workouts
  where plan_id = 'b1000000-0000-4000-8000-0000000000b1' and scheduled_date = current_date + 9;
  if w.notes is not null or w.duration is not null or w.pace is not null or w.week <> 3 then
    raise exception 'FAIL: blank notes / missing duration and pace were not stored as null: % % % week %', w.notes, w.duration, w.pace, w.week;
  end if;
  if (select count(*) from public.workouts where plan_id = 'b1000000-0000-4000-8000-0000000000b1') <> 6 then
    raise exception 'FAIL: expected 6 rows on B''s plan after two saves';
  end if;
end $$;

-- date_taken: a day with a workout; a day with two rows ---------------------------------
set local role authenticated;
select pg_temp.act_as('bbbbbbbb-0000-4000-8000-00000000000b');
select pg_temp.expect_text(
  public.athlete_add_own_workout('b1000000-0000-4000-8000-0000000000b1', current_date + 2, 'easy', 5),
  'date_taken', 'day with an AI workout');
select pg_temp.expect_text(
  public.athlete_add_own_workout('b1000000-0000-4000-8000-0000000000b1', current_date + 6, 'easy', 5),
  'date_taken', 'day with a rest row and a workout');
reset role;
do $$
begin
  if (select count(*) from public.workouts where plan_id = 'b1000000-0000-4000-8000-0000000000b1' and scheduled_date = current_date + 2) <> 1
     or (select count(*) from public.workouts where plan_id = 'b1000000-0000-4000-8000-0000000000b1' and scheduled_date = current_date + 6) <> 2
     or exists (select 1 from public.workouts where id = 'b0000003-0000-4000-8000-0000000000b3' and type <> 'rest') then
    raise exception 'FAIL: date_taken changed the day';
  end if;
end $$;

-- saved: the day's single unlocked rest row is filled in place ---------------------------
set local role authenticated;
select pg_temp.act_as('bbbbbbbb-0000-4000-8000-00000000000b');
select pg_temp.expect_text(
  public.athlete_add_own_workout('b1000000-0000-4000-8000-0000000000b1', current_date + 3, 'intervals', 7, null, null, 'own intervals'),
  'saved', 'fill the rest row');
reset role;
do $$
declare
  w record;
begin
  if (select count(*) from public.workouts where plan_id = 'b1000000-0000-4000-8000-0000000000b1' and scheduled_date = current_date + 3) <> 1 then
    raise exception 'FAIL: filling the rest row changed the row count';
  end if;
  select * into w from public.workouts where id = 'b0000002-0000-4000-8000-0000000000b2';
  if not found then
    raise exception 'FAIL: the rest row lost its id';
  end if;
  if w.type is distinct from 'intervals' or w.distance is distinct from 7 or w.notes is distinct from 'own intervals' then
    raise exception 'FAIL: the rest row was not filled: % % %', w.type, w.distance, w.notes;
  end if;
  if w.duration is not null or w.pace is not null or w.workout_structure is not null or w.intensity is not null then
    raise exception 'FAIL: the old prescription was kept on the filled rest row: % % % %', w.duration, w.pace, w.workout_structure, w.intensity;
  end if;
  if w.locked or w.source <> 'ai' then
    raise exception 'FAIL: the filled rest row is no longer an unlocked AI row';
  end if;
end $$;

-- date_taken: a locked coach rest row stays ---------------------------------------------
-- The coach deletes B's +2 run: the day becomes a locked coach rest row (M6a AC3).
set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select public.coach_delete_workout('b0000001-0000-4000-8000-0000000000b1', 0);
select pg_temp.act_as('bbbbbbbb-0000-4000-8000-00000000000b');
select pg_temp.expect_text(
  public.athlete_add_own_workout('b1000000-0000-4000-8000-0000000000b1', current_date + 2, 'easy', 5, 30, 360, 'mine'),
  'date_taken', 'locked coach rest row');
reset role;
do $$
begin
  if (select count(*) from public.workouts where plan_id = 'b1000000-0000-4000-8000-0000000000b1' and scheduled_date = current_date + 2) <> 1
     or not exists (select 1 from public.workouts
                    where id = 'b0000001-0000-4000-8000-0000000000b1'
                      and type = 'rest' and locked and source = 'coach' and notes is null) then
    raise exception 'FAIL: the locked coach rest row was changed or a second row was added';
  end if;
end $$;

-- date_taken: a completed rest row is never filled ---------------------------------------
-- The run matcher can complete a rest row (complete_run_workout does not exclude
-- rest); filling it would show the new workout as already run.
insert into public.workouts (id, plan_id, auth_user_id, week, day, type, distance, completed, completed_at, scheduled_date)
values ('b0000005-0000-4000-8000-0000000000b5', 'b1000000-0000-4000-8000-0000000000b1', 'bbbbbbbb-0000-4000-8000-00000000000b',
        2, to_char(current_date + 4, 'Dy'), 'rest', 0, true, now(), current_date + 4);
set local role authenticated;
select pg_temp.act_as('bbbbbbbb-0000-4000-8000-00000000000b');
select pg_temp.expect_text(
  public.athlete_add_own_workout('b1000000-0000-4000-8000-0000000000b1', current_date + 4, 'easy', 5),
  'date_taken', 'completed rest row');
reset role;
do $$
begin
  if (select count(*) from public.workouts where plan_id = 'b1000000-0000-4000-8000-0000000000b1' and scheduled_date = current_date + 4) <> 1
     or not exists (select 1 from public.workouts where id = 'b0000005-0000-4000-8000-0000000000b5' and type = 'rest' and completed) then
    raise exception 'FAIL: the completed rest row was filled or a second row was added';
  end if;
end $$;

-- Solo user: the same function, no link needed ---------------------------------------------
set local role authenticated;
select pg_temp.act_as('55555555-0000-4000-8000-000000000005');
select pg_temp.expect_text(
  public.athlete_add_own_workout('51000000-0000-4000-8000-000000000051', current_date + 1, 'recovery', 3),
  'saved', 'solo user, empty day');
select pg_temp.expect_text(
  public.athlete_add_own_workout('51000000-0000-4000-8000-000000000051', current_date + 1, 'recovery', 3),
  'date_taken', 'solo user, same day again');
reset role;
do $$
begin
  if (select count(*) from public.workouts where plan_id = '51000000-0000-4000-8000-000000000051') <> 1 then
    raise exception 'FAIL: the solo user''s plan should hold exactly one row';
  end if;
end $$;

-- A past day raises workout_not_editable; today is still allowed ---------------------------
-- No notification_prefs row and the plan's created_in_timezone is UTC, so the
-- runner's today is the UTC date, the same as current_date in this database.
insert into public.workouts (id, plan_id, auth_user_id, week, day, type, distance, completed, scheduled_date)
values ('b0000006-0000-4000-8000-0000000000b6', 'b1000000-0000-4000-8000-0000000000b1', 'bbbbbbbb-0000-4000-8000-00000000000b',
        1, to_char(current_date - 1, 'Dy'), 'rest', 0, false, current_date - 1);
set local role authenticated;
select pg_temp.act_as('bbbbbbbb-0000-4000-8000-00000000000b');
select pg_temp.expect_error_msg(
  $q$select public.athlete_add_own_workout('b1000000-0000-4000-8000-0000000000b1', current_date - 1, 'easy', 5)$q$,
  'P0001', 'workout_not_editable', 'past unlocked rest row');
select pg_temp.expect_error_msg(
  $q$select public.athlete_add_own_workout('b1000000-0000-4000-8000-0000000000b1', current_date - 5, 'easy', 5)$q$,
  'P0001', 'workout_not_editable', 'past empty day');
select pg_temp.expect_text(
  public.athlete_add_own_workout('b1000000-0000-4000-8000-0000000000b1', current_date, 'easy', 5),
  'saved', 'today, empty day');
reset role;
do $$
begin
  if not exists (select 1 from public.workouts
                 where id = 'b0000006-0000-4000-8000-0000000000b6' and type = 'rest' and distance = 0)
     or (select count(*) from public.workouts
         where plan_id = 'b1000000-0000-4000-8000-0000000000b1' and scheduled_date = current_date - 1) <> 1
     or exists (select 1 from public.workouts
                where plan_id = 'b1000000-0000-4000-8000-0000000000b1' and scheduled_date = current_date - 5) then
    raise exception 'FAIL: a past day was written';
  end if;
  if not exists (select 1 from public.workouts
                 where plan_id = 'b1000000-0000-4000-8000-0000000000b1' and scheduled_date = current_date and type = 'easy') then
    raise exception 'FAIL: today was not saved';
  end if;
end $$;

do $$ begin raise notice 'athlete_add_own_workout: PASS'; end $$;

rollback;
