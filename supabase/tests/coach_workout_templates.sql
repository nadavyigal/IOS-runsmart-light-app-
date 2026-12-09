-- Test for 20261209130000_coach_workout_templates.sql (story C8.10, M8, Batch E).
--
-- Proves:
--   * Owner-only read: a coach reads only their own templates; another coach
--     gets 0 rows; anon cannot read the table at all.
--   * Owner-only write: no direct INSERT / UPDATE / DELETE for clients;
--     coach_save_template inserts, then updates by id; another coach's save of
--     the same id raises template_not_found; another coach's delete changes
--     nothing; a non-coach cannot save; anon cannot execute any of the RPCs.
--   * Field rules: name 1-80 characters, notes up to 2000, the workout field
--     and structure rules of coach_workout_fields_check.
--   * Template edits and deletes never change a workout already added.
--   * coach_assign_workout: adds for eligible athletes (empty day, replaces an
--     AI workout), reports skipped athletes with reasons (link_inactive,
--     v2_unavailable, no_plan, has_coach_workout, already_ran from a completed
--     workout and from a run), queues one plan update per added athlete, an
--     unlinked athlete id fails the whole call, and a failure after a write
--     rolls the whole call back (all-or-nothing). Kill switch off raises
--     v2_unavailable.
--   * Account deletion purges templates (auth.users cascade through
--     coach_profiles, and the coach_profiles delete that delete_account runs).
--
-- Raises on the first failure; prints "coach_workout_templates: PASS" otherwise.
-- Inserts auth.users rows. Refuses to run if auth.users is not empty, so it can
-- only run on a blank throwaway Postgres (supabase/postgres image), never production.
--
-- Run (CI's matrix row lists the same files):
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/coach_workout_locks_fixture.sql
--   (prerequisite migrations, see the coach_workout_templates row in pr-checks.yml)
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261209130000_coach_workout_templates.sql   (twice)
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/coach_workout_templates.sql

begin;

do $$
begin
  if exists (select 1 from auth.users) then
    raise exception 'coach_workout_templates.sql refused: auth.users is not empty. Run it only on a blank throwaway Postgres.';
  end if;
end $$;

-- Users. A and C are coaches. A coaches B, E, F, G, H, I (active, v2), R
-- (revoked) and V (active, not v2). S is a solo user with no link.
--   B  AI easy workout on day D            -> added, replaces 'easy'
--   I  empty day D                          -> added, replaces nothing
--   E  no plan                              -> no_plan
--   F  coach workout on day D               -> has_coach_workout
--   G  completed workout on day D           -> already_ran
--   H  no workout, but a run on day D       -> already_ran
--   R  revoked link                         -> link_inactive
--   V  link_is_v2 false                     -> v2_unavailable
insert into auth.users (id, email, aud, role) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'coach-a@example.com', 'authenticated', 'authenticated'),
  ('cccccccc-0000-4000-8000-00000000000c', 'coach-c@example.com', 'authenticated', 'authenticated'),
  ('bbbbbbbb-0000-4000-8000-00000000000b', 'athlete-b@example.com', 'authenticated', 'authenticated'),
  ('99999999-0000-4000-8000-000000000009', 'athlete-i@example.com', 'authenticated', 'authenticated'),
  ('eeeeeeee-0000-4000-8000-00000000000e', 'athlete-e@example.com', 'authenticated', 'authenticated'),
  ('ffffffff-0000-4000-8000-00000000000f', 'athlete-f@example.com', 'authenticated', 'authenticated'),
  ('11111111-0000-4000-8000-000000000001', 'athlete-g@example.com', 'authenticated', 'authenticated'),
  ('22222222-0000-4000-8000-000000000002', 'athlete-h@example.com', 'authenticated', 'authenticated'),
  ('dddddddd-0000-4000-8000-00000000000d', 'athlete-r@example.com', 'authenticated', 'authenticated'),
  ('66666666-0000-4000-8000-000000000006', 'athlete-v@example.com', 'authenticated', 'authenticated'),
  ('55555555-0000-4000-8000-000000000005', 'solo-s@example.com', 'authenticated', 'authenticated');

insert into public.coach_profiles (user_id, display_name) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'Dana'),
  ('cccccccc-0000-4000-8000-00000000000c', 'Ron');

insert into public.coach_athlete_links (coach_id, athlete_id, status, consented_at, revoked_at)
select 'aaaaaaaa-0000-4000-8000-00000000000a'::uuid, a::uuid, 'active', now(), null
from unnest(array['bbbbbbbb-0000-4000-8000-00000000000b', '99999999-0000-4000-8000-000000000009',
                  'eeeeeeee-0000-4000-8000-00000000000e', 'ffffffff-0000-4000-8000-00000000000f',
                  '11111111-0000-4000-8000-000000000001', '22222222-0000-4000-8000-000000000002',
                  '66666666-0000-4000-8000-000000000006']) a;
insert into public.coach_athlete_links (coach_id, athlete_id, status, consented_at, revoked_at) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'dddddddd-0000-4000-8000-00000000000d', 'revoked',
   now() - interval '2 days', now() - interval '1 day');

insert into public.client_capabilities (user_id, coach_v2, channel)
select u.id, u.id <> '66666666-0000-4000-8000-000000000006'::uuid,
       case when u.id = '66666666-0000-4000-8000-000000000006'::uuid then 'app_store' else 'testflight' end
from auth.users u;

-- Plans (everyone except E), started a week ago.
insert into public.plans (id, profile_id, auth_user_id, title, start_date, end_date, is_active)
select gen_random_uuid(), u.id, u.id, 'plan', current_date - 7, current_date + 60, true
from auth.users u
where u.id not in ('aaaaaaaa-0000-4000-8000-00000000000a', 'cccccccc-0000-4000-8000-00000000000c',
                   'eeeeeeee-0000-4000-8000-00000000000e', '55555555-0000-4000-8000-000000000005');

-- Day D is current_date + 2 (UTC plan time zone, so it is in everyone's future).
insert into public.workouts (id, plan_id, auth_user_id, week, day, type, distance, duration, pace, notes,
                             completed, scheduled_date)
select 'b0000001-0000-4000-8000-0000000000b1', p.id, p.auth_user_id, 2, to_char(current_date + 2, 'Dy'),
       'easy', 5, 30, 360, 'AI easy', false, current_date + 2
from public.plans p where p.auth_user_id = 'bbbbbbbb-0000-4000-8000-00000000000b';
insert into public.workouts (id, plan_id, auth_user_id, week, day, type, distance, duration, pace, notes,
                             completed, scheduled_date)
select '10000001-0000-4000-8000-000000000011', p.id, p.auth_user_id, 2, to_char(current_date + 2, 'Dy'),
       'easy', 5, 30, 360, 'done early', true, current_date + 2
from public.plans p where p.auth_user_id = '11111111-0000-4000-8000-000000000001';
insert into public.runs (auth_user_id, type, distance, duration, completed_at)
values ('22222222-0000-4000-8000-000000000002', 'easy', 5, 1800,
        ((current_date + 2)::timestamp + interval '7 hours') at time zone 'UTC');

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

create function pg_temp.expect_int(actual bigint, expected bigint, label text) returns void
language plpgsql as $$
begin
  if actual is distinct from expected then
    raise exception 'FAIL: % was %, expected %', label, actual, expected;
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
  pg_temp.expect_error_msg(text, text, text, text), pg_temp.expect_int(bigint, bigint, text),
  pg_temp.expect_text(text, text, text)
  to authenticated, anon;

-- Shape -----------------------------------------------------------------------------
do $$
begin
  if not (select relrowsecurity from pg_class where oid = 'public.coach_workout_templates'::regclass) then
    raise exception 'FAIL: RLS is off on coach_workout_templates';
  end if;
  if (select count(*) from pg_policies where schemaname = 'public' and tablename = 'coach_workout_templates') <> 1 then
    raise exception 'FAIL: expected exactly one policy (owner select) after applying twice';
  end if;
  if exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'coach_workout_templates'
             and cmd <> 'SELECT') then
    raise exception 'FAIL: a write policy exists on coach_workout_templates';
  end if;
  if has_table_privilege('authenticated', 'public.coach_workout_templates', 'INSERT')
     or has_table_privilege('authenticated', 'public.coach_workout_templates', 'UPDATE')
     or has_table_privilege('authenticated', 'public.coach_workout_templates', 'DELETE')
     or has_table_privilege('anon', 'public.coach_workout_templates', 'SELECT') then
    raise exception 'FAIL: clients have direct write grants, or anon can read';
  end if;
  if has_function_privilege('anon', 'public.coach_save_template(uuid, text, text, numeric, integer, integer, text, jsonb, text)', 'EXECUTE')
     or has_function_privilege('anon', 'public.coach_delete_template(uuid)', 'EXECUTE')
     or has_function_privilege('anon', 'public.coach_assign_workout(uuid[], date, uuid, text, numeric, integer, integer, text, jsonb, text)', 'EXECUTE') then
    raise exception 'FAIL: anon can execute a template RPC';
  end if;
end $$;

-- Save, read, update ---------------------------------------------------------------
set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');

select pg_temp.expect_text(
  (public.coach_save_template('7e000001-0000-4000-8000-000000000071', '  6 × 800 m  ', 'intervals', 7, 52, 280,
    'Warm up well',
    '{"steps":[{"type":"warmup","duration_seconds":600},{"type":"interval","reps_count":6,"rep_distance":"800m"}]}'::jsonb,
    'threshold')).name,
  '6 × 800 m', 'save trims and stores the name');
select public.coach_save_template('7e000002-0000-4000-8000-000000000072', 'Easy 5 km', 'easy', 5);
select pg_temp.expect_int((select count(*) from public.coach_workout_templates), 2, 'A reads both templates');

-- Update by id: same row, new fields, updated_at moves.
select pg_temp.expect_text(
  (public.coach_save_template('7e000002-0000-4000-8000-000000000072', 'Easy 6 km', 'easy', 6, 36)).name,
  'Easy 6 km', 'save of an existing id updates it');
select pg_temp.expect_int((select count(*) from public.coach_workout_templates), 2, 'update did not add a row');
select pg_temp.expect_int((select distance::bigint from public.coach_workout_templates
                           where id = '7e000002-0000-4000-8000-000000000072'), 6, 'update changed distance');

-- Field rules.
select pg_temp.expect_error_msg(
  $q$select public.coach_save_template('7e000003-0000-4000-8000-000000000073', '   ', 'easy', 5)$q$,
  '22023', 'invalid_template', 'blank name');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_template('7e000003-0000-4000-8000-000000000073', repeat('x', 81), 'easy', 5)$q$,
  '22023', 'invalid_template', 'name over 80');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_template(null, 'No id', 'easy', 5)$q$,
  '22023', 'invalid_template', 'missing id');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_template('7e000003-0000-4000-8000-000000000073', 'Long notes', 'easy', 5, null, null, repeat('n', 2001))$q$,
  '22023', 'invalid_workout', 'notes over 2000');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_template('7e000003-0000-4000-8000-000000000073', 'Bad type', 'jog', 5)$q$,
  '22023', 'invalid_workout', 'bad type');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_template('7e000003-0000-4000-8000-000000000073', 'Bad structure', 'easy', 5, null, null, null, '{"steps":[]}'::jsonb)$q$,
  '22023', 'invalid_structure', 'empty steps');
select public.coach_save_template('7e000004-0000-4000-8000-000000000074', repeat('x', 80), 'easy', 5, null, null, repeat('n', 2000));

-- No direct writes.
select pg_temp.expect_error_msg(
  $q$insert into public.coach_workout_templates (id, coach_id, name, type, distance)
     values (gen_random_uuid(), 'aaaaaaaa-0000-4000-8000-00000000000a', 'Direct', 'easy', 5)$q$,
  '42501', null, 'direct insert');
select pg_temp.expect_error_msg(
  $q$update public.coach_workout_templates set name = 'Direct' where id = '7e000001-0000-4000-8000-000000000071'$q$,
  '42501', null, 'direct update');
select pg_temp.expect_error_msg(
  $q$delete from public.coach_workout_templates where id = '7e000001-0000-4000-8000-000000000071'$q$,
  '42501', null, 'direct delete');

-- Another coach: 0 rows, cannot overwrite, cannot delete.
select pg_temp.act_as('cccccccc-0000-4000-8000-00000000000c');
select pg_temp.expect_int((select count(*) from public.coach_workout_templates), 0, 'coach C reads 0 rows');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_template('7e000001-0000-4000-8000-000000000071', 'Mine now', 'easy', 5)$q$,
  'P0002', 'template_not_found', 'C saves over A''s id');
reset role;
select pg_temp.expect_text((select name from public.coach_workout_templates
                            where id = '7e000001-0000-4000-8000-000000000071'), '6 × 800 m', 'A''s row untouched by C''s save');
set local role authenticated;
select pg_temp.act_as('cccccccc-0000-4000-8000-00000000000c');
select pg_temp.expect_text(public.coach_delete_template('7e000001-0000-4000-8000-000000000071')::text,
  'false', 'C deletes A''s template');
select public.coach_save_template('7e0000c1-0000-4000-8000-0000000000c1', 'Ron hills', 'hill', 8);
select pg_temp.expect_int((select count(*) from public.coach_workout_templates), 1, 'C reads only its own row');
select pg_temp.expect_error_msg(
  $q$select public.coach_assign_workout(array['bbbbbbbb-0000-4000-8000-00000000000b']::uuid[], current_date + 5,
     '7e000001-0000-4000-8000-000000000071')$q$,
  'P0002', 'template_not_found', 'C assigns A''s template');

-- A non-coach cannot save; anon can do nothing.
select pg_temp.act_as('55555555-0000-4000-8000-000000000005');
select pg_temp.expect_int((select count(*) from public.coach_workout_templates), 0, 'solo user reads 0 rows');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_template('7e000005-0000-4000-8000-000000000075', 'Solo', 'easy', 5)$q$,
  '42501', 'not_coach', 'non-coach save');
select pg_temp.expect_error_msg(
  $q$select public.coach_delete_template('7e000001-0000-4000-8000-000000000071')$q$,
  '42501', 'not_coach', 'non-coach delete');

reset role;
set local role anon;
select pg_temp.act_as_anon();
select pg_temp.expect_error_msg($q$select count(*) from public.coach_workout_templates$q$, '42501', null, 'anon select');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_template('7e000006-0000-4000-8000-000000000076', 'Anon', 'easy', 5)$q$,
  '42501', null, 'anon save');
select pg_temp.expect_error_msg(
  $q$select public.coach_delete_template('7e000001-0000-4000-8000-000000000071')$q$, '42501', null, 'anon delete');
select pg_temp.expect_error_msg(
  $q$select public.coach_assign_workout(array['bbbbbbbb-0000-4000-8000-00000000000b']::uuid[], current_date + 5)$q$,
  '42501', null, 'anon assign');
reset role;

-- Assign ------------------------------------------------------------------------------
-- F gets a coach workout on day D first, through the normal coach RPC.
set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select public.coach_create_workout('ffffffff-0000-4000-8000-00000000000f', 'f0000001-0000-4000-8000-0000000000f1',
  current_date + 2, 'tempo', 8);

-- An athlete id with no link fails the whole call.
select pg_temp.expect_error_msg(
  $q$select public.coach_assign_workout(array['bbbbbbbb-0000-4000-8000-00000000000b',
     '55555555-0000-4000-8000-000000000005']::uuid[], current_date + 2, '7e000001-0000-4000-8000-000000000071')$q$,
  '42501', 'not_coach', 'assign with an unlinked athlete');
select pg_temp.expect_error_msg(
  $q$select public.coach_assign_workout('{}'::uuid[], current_date + 2, '7e000001-0000-4000-8000-000000000071')$q$,
  '22023', 'invalid_assign', 'assign to nobody');
select pg_temp.expect_error_msg(
  $q$select public.coach_assign_workout(array['bbbbbbbb-0000-4000-8000-00000000000b']::uuid[], current_date + 2,
     null, 'jog', 5)$q$,
  '22023', 'invalid_workout', 'assign inline with a bad type');

-- All-or-nothing: I (sorted first) is written, then B's update fails. Nothing stays.
reset role;
create function pg_temp.fail_for_b() returns trigger language plpgsql as $$
begin
  if new.auth_user_id = 'bbbbbbbb-0000-4000-8000-00000000000b' then
    raise exception 'injected failure' using errcode = 'XX000';
  end if;
  return new;
end $$;
create trigger zz_fail_for_b before update on public.workouts
  for each row execute function pg_temp.fail_for_b();
set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select pg_temp.expect_error_msg(
  $q$select public.coach_assign_workout(array['bbbbbbbb-0000-4000-8000-00000000000b',
     '99999999-0000-4000-8000-000000000009']::uuid[], current_date + 2, '7e000001-0000-4000-8000-000000000071')$q$,
  'XX000', 'injected failure', 'assign that fails after a write');
reset role;
drop trigger zz_fail_for_b on public.workouts;
do $$
begin
  if exists (select 1 from public.workouts where auth_user_id = '99999999-0000-4000-8000-000000000009') then
    raise exception 'FAIL: all-or-nothing: I kept a workout from a failed assign';
  end if;
  if (select source from public.workouts where id = 'b0000001-0000-4000-8000-0000000000b1') <> 'ai' then
    raise exception 'FAIL: all-or-nothing: B''s AI workout changed';
  end if;
end $$;

-- Kill switch off.
update public.runtime_flags set enabled = false where key = 'coach_v2';
set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select pg_temp.expect_error_msg(
  $q$select public.coach_assign_workout(array['bbbbbbbb-0000-4000-8000-00000000000b']::uuid[], current_date + 2,
     '7e000001-0000-4000-8000-000000000071')$q$,
  'P0001', 'v2_unavailable', 'assign with the kill switch off');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_template('7e000007-0000-4000-8000-000000000077', 'Off', 'easy', 5)$q$,
  'P0001', 'v2_unavailable', 'save with the kill switch off');
reset role;
update public.runtime_flags set enabled = true where key = 'coach_v2';

-- The real assign.
create temp table assign_result (r jsonb);
grant all on assign_result to authenticated;
set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
insert into assign_result
select public.coach_assign_workout(
  array['bbbbbbbb-0000-4000-8000-00000000000b', '99999999-0000-4000-8000-000000000009',
        'eeeeeeee-0000-4000-8000-00000000000e', 'ffffffff-0000-4000-8000-00000000000f',
        '11111111-0000-4000-8000-000000000001', '22222222-0000-4000-8000-000000000002',
        'dddddddd-0000-4000-8000-00000000000d', '66666666-0000-4000-8000-000000000006',
        'bbbbbbbb-0000-4000-8000-00000000000b']::uuid[],
  current_date + 2, '7e000001-0000-4000-8000-000000000071');
reset role;

do $$
declare
  v jsonb := (select r from assign_result);
  v_skip jsonb;
begin
  if jsonb_array_length(v -> 'added') <> 2 then
    raise exception 'FAIL: expected 2 added, got %', v;
  end if;
  if not (v -> 'added') @> '[{"athlete_id":"bbbbbbbb-0000-4000-8000-00000000000b","replaced":"easy","workout_id":"b0000001-0000-4000-8000-0000000000b1"}]'::jsonb
     or not (v -> 'added') @> '[{"athlete_id":"99999999-0000-4000-8000-000000000009","replaced":null}]'::jsonb then
    raise exception 'FAIL: added list wrong: %', v -> 'added';
  end if;
  v_skip := v -> 'skipped';
  if jsonb_array_length(v_skip) <> 6
     or not v_skip @> '[{"athlete_id":"eeeeeeee-0000-4000-8000-00000000000e","reason":"no_plan"}]'::jsonb
     or not v_skip @> '[{"athlete_id":"ffffffff-0000-4000-8000-00000000000f","reason":"has_coach_workout"}]'::jsonb
     or not v_skip @> '[{"athlete_id":"11111111-0000-4000-8000-000000000001","reason":"already_ran"}]'::jsonb
     or not v_skip @> '[{"athlete_id":"22222222-0000-4000-8000-000000000002","reason":"already_ran"}]'::jsonb
     or not v_skip @> '[{"athlete_id":"dddddddd-0000-4000-8000-00000000000d","reason":"link_inactive"}]'::jsonb
     or not v_skip @> '[{"athlete_id":"66666666-0000-4000-8000-000000000006","reason":"v2_unavailable"}]'::jsonb then
    raise exception 'FAIL: skipped list wrong: %', v_skip;
  end if;
  -- B's AI row became the template's coach workout, same id, locked.
  if not exists (select 1 from public.workouts w where w.id = 'b0000001-0000-4000-8000-0000000000b1'
                 and w.source = 'coach' and w.locked and w.type = 'intervals' and w.distance = 7
                 and w.notes = 'Warm up well' and w.intensity = 'threshold'
                 and w.workout_structure -> 'steps' -> 1 ->> 'reps_count' = '6'
                 and w.coach_id = 'aaaaaaaa-0000-4000-8000-00000000000a' and w.coach_revision = 1) then
    raise exception 'FAIL: B''s replaced workout is wrong';
  end if;
  if (select count(*) from public.workouts w where w.auth_user_id = '99999999-0000-4000-8000-000000000009'
      and w.scheduled_date = current_date + 2 and w.source = 'coach' and w.locked and w.type = 'intervals') <> 1 then
    raise exception 'FAIL: I did not get exactly one coach workout';
  end if;
  -- F's coach workout and G's completed workout are untouched.
  if (select type from public.workouts where id = 'f0000001-0000-4000-8000-0000000000f1') <> 'tempo'
     or (select source from public.workouts where id = '10000001-0000-4000-8000-000000000011') <> 'ai' then
    raise exception 'FAIL: a skipped athlete''s day changed';
  end if;
  -- One queued plan update per added athlete.
  if (select count(*) from public.athlete_plan_update_queue
      where athlete_id in ('bbbbbbbb-0000-4000-8000-00000000000b', '99999999-0000-4000-8000-000000000009')
        and sent_at is null) <> 2 then
    raise exception 'FAIL: added athletes were not queued for the bundled push';
  end if;
end $$;

-- Assigning the same day again: both now have a coach workout.
set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select pg_temp.expect_int(
  jsonb_array_length(public.coach_assign_workout(array['bbbbbbbb-0000-4000-8000-00000000000b',
    '99999999-0000-4000-8000-000000000009']::uuid[], current_date + 2,
    '7e000001-0000-4000-8000-000000000071') -> 'added'),
  0, 'a second assign on the same day adds nothing');

-- Template edits and deletes leave added workouts as they are (AC3).
select public.coach_save_template('7e000001-0000-4000-8000-000000000071', 'Renamed', 'easy', 3, 20, 400, 'new notes');
select pg_temp.expect_text(public.coach_delete_template('7e000001-0000-4000-8000-000000000071')::text,
  'true', 'A deletes its template');
select pg_temp.expect_text(public.coach_delete_template('7e000001-0000-4000-8000-000000000071')::text,
  'false', 'a second delete is a no-op');
reset role;
do $$
begin
  if (select count(*) from public.workouts w
      where w.auth_user_id in ('bbbbbbbb-0000-4000-8000-00000000000b', '99999999-0000-4000-8000-000000000009')
        and w.scheduled_date = current_date + 2 and w.type = 'intervals' and w.distance = 7
        and w.notes = 'Warm up well') <> 2 then
    raise exception 'FAIL: editing or deleting a template changed workouts already added';
  end if;
end $$;

-- Inline assign (no template) and the past-day skip.
set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select pg_temp.expect_int(
  jsonb_array_length(public.coach_assign_workout(array['bbbbbbbb-0000-4000-8000-00000000000b']::uuid[],
    current_date + 9, null, 'long', 14, 80, 380, 'Inline') -> 'added'),
  1, 'inline assign adds one');
select pg_temp.expect_text(
  public.coach_assign_workout(array['bbbbbbbb-0000-4000-8000-00000000000b']::uuid[], current_date - 3,
    null, 'easy', 5) -> 'skipped' -> 0 ->> 'reason',
  'past_day', 'assign to a past day is skipped');
select pg_temp.expect_text(
  public.coach_assign_workout(array['bbbbbbbb-0000-4000-8000-00000000000b']::uuid[], current_date + 400,
    null, 'easy', 5) -> 'skipped' -> 0 ->> 'reason',
  'too_far', 'assign more than a year out is skipped');
reset role;

-- 500-template cap ---------------------------------------------------------------------
-- Fill coach A to exactly 500 as the table owner, then: a new save fails with
-- template_limit, an update to an existing template still works, and coach C is unaffected.
insert into public.coach_workout_templates (id, coach_id, name, type, distance)
select gen_random_uuid(), 'aaaaaaaa-0000-4000-8000-00000000000a', 'Filler ' || g, 'easy', 5
from generate_series(1, 500 - (select count(*) from public.coach_workout_templates
                               where coach_id = 'aaaaaaaa-0000-4000-8000-00000000000a')) g;
set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select pg_temp.expect_int((select count(*) from public.coach_workout_templates), 500, 'A has 500 templates');
select pg_temp.expect_error_msg(
  $q$select public.coach_save_template('7e0001f5-0000-4000-8000-0000000001f5', 'Number 501', 'easy', 5)$q$,
  'P0001', 'template_limit', 'the 501st save');
reset role;
select pg_temp.expect_int((select count(*) from public.coach_workout_templates
                           where id = '7e0001f5-0000-4000-8000-0000000001f5'), 0, 'a refused save at the cap leaves no row');
set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select pg_temp.expect_text(
  (public.coach_save_template('7e000002-0000-4000-8000-000000000072', 'Easy 7 km', 'easy', 7)).name,
  'Easy 7 km', 'an update at 500 still works');
select pg_temp.expect_int((select count(*) from public.coach_workout_templates), 500, 'A still has 500 after the update');
select pg_temp.act_as('cccccccc-0000-4000-8000-00000000000c');
select pg_temp.expect_text(
  (public.coach_save_template('7e0000c2-0000-4000-8000-0000000000c2', 'Ron tempo', 'tempo', 8)).name,
  'Ron tempo', 'another coach is not capped by A');
reset role;

-- Account deletion purges templates --------------------------------------------------
-- delete_account removes coach_profiles; the auth.users delete cascades too.
delete from public.coach_profiles where user_id = 'cccccccc-0000-4000-8000-00000000000c';
delete from auth.users where id = 'aaaaaaaa-0000-4000-8000-00000000000a';
do $$
begin
  if exists (select 1 from public.coach_workout_templates) then
    raise exception 'FAIL: account deletion left templates behind';
  end if;
end $$;

do $$ begin raise notice 'coach_workout_templates: PASS'; end $$;

rollback;
