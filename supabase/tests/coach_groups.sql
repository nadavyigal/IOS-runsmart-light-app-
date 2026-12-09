-- C8.14 (M11). Proves clubs (coach_groups) and the unlocked Plan Mode.
--
-- A (Dana) is a pilot Group Plan coach with an invite and athlete B. C (Ron) is an
-- Individual Plans coach with athlete D. E (Noa) is a coach with an old ungrouped
-- invite and no Plan Mode. F and G are new athletes. Proves:
--   * backfill: one "My club" per coach with a Plan Mode, from plan_mode and
--     coach_group_plans; the existing invite and active links map to it; E gets none;
--     a second run changes nothing; lookup_invite on the old code answers as before,
--     plus group_id and group_name;
--   * RLS: owner select only on coach_groups, no client writes, anon nothing;
--   * create_coach_group: name, mode and settings, each club with its own code;
--     bad names and settings are refused; a coach's first club adopts the old invite;
--   * update_coach_group and set_plan_mode change only the club row (new joiners),
--     never an athlete's plan or link; set_plan_mode no longer raises plan_mode_locked;
--   * join_coach and join_coach_v2 write the invite's club on the link; get_my_coach
--     answers with the athlete's club's mode;
--   * move_athlete_to_group changes only the link's group_id, and only for the
--     coach's own athlete and club;
--   * delete_coach_group with an active athlete raises "Move or remove its athletes
--     first" and changes nothing; an empty club is deleted and its code stops working.
-- Raises on the first failure. Prints "coach_groups: PASS" otherwise.
--
-- Refuses to run unless auth.users is empty, so it can only run on a blank
-- throwaway Postgres, never production.
--
-- Run (CI db matrix row coach_groups), on a blank database:
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/coach_read_fixture.sql
--   for f in 20261114210000_coach_role_and_invites 20261115091000_coach_athlete_links \
--            20261115194500_leave_coach 20261117130000_coach_plan_mode_group_settings \
--            20261117160000_lookup_invite_group_plan 20261118160000_get_my_coach \
--            20261121100000_coach_v2_gate 20261121110000_coach_consent_v2; do
--     psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/$f.sql; done
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261209120000_coach_groups.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261209120000_coach_groups.sql
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/coach_groups.sql

begin;

do $$
begin
  if exists (select 1 from auth.users) then
    raise exception 'coach_groups.sql refused: auth.users is not empty. Run it only on a blank throwaway Postgres.';
  end if;
  if to_regclass('public.plans') is null or to_regclass('public.workouts') is null then
    raise exception 'coach_groups.sql needs supabase/tests/coach_read_fixture.sql first.';
  end if;
end $$;

insert into auth.users (id, email, aud, role) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'coach-a@example.com', 'authenticated', 'authenticated'),
  ('bbbbbbbb-0000-4000-8000-00000000000b', 'athlete-b@example.com', 'authenticated', 'authenticated'),
  ('cccccccc-0000-4000-8000-00000000000c', 'coach-c@example.com', 'authenticated', 'authenticated'),
  ('dddddddd-0000-4000-8000-00000000000d', 'athlete-d@example.com', 'authenticated', 'authenticated'),
  ('eeeeeeee-0000-4000-8000-00000000000e', 'coach-e@example.com', 'authenticated', 'authenticated'),
  ('ffffffff-0000-4000-8000-00000000000f', 'athlete-f@example.com', 'authenticated', 'authenticated'),
  ('99999999-0000-4000-8000-000000000009', 'athlete-g@example.com', 'authenticated', 'authenticated');

-- Pre-M11 state, as production has it: Plan Mode on the profile, settings in
-- coach_group_plans, ungrouped invites and links.
insert into public.coach_profiles (user_id, display_name, plan_mode) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'Dana', 'group'),
  ('cccccccc-0000-4000-8000-00000000000c', 'Ron', 'individual'),
  ('eeeeeeee-0000-4000-8000-00000000000e', 'Noa', null);

insert into public.coach_group_plans (coach_id, goal, target_distance, race_date, level, runs_per_week)
values ('aaaaaaaa-0000-4000-8000-00000000000a', 'distance', 'half-marathon', current_date + 70, 'intermediate', 4);

insert into public.coach_invites (coach_id, code) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'AAAAAA'),
  ('cccccccc-0000-4000-8000-00000000000c', 'CCCCCC'),
  ('eeeeeeee-0000-4000-8000-00000000000e', 'EEEEEE');

insert into public.coach_athlete_links (coach_id, athlete_id, status, consented_at) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'bbbbbbbb-0000-4000-8000-00000000000b', 'active', now() - interval '20 days'),
  ('cccccccc-0000-4000-8000-00000000000c', 'dddddddd-0000-4000-8000-00000000000d', 'active', now() - interval '10 days');

insert into public.plans (id, profile_id, auth_user_id, title, start_date, end_date, is_active) values
  ('b0000000-0000-4000-8000-0000000000b1', 'bbbbbbbb-0000-4000-8000-00000000000b',
   'bbbbbbbb-0000-4000-8000-00000000000b', 'Half marathon', current_date - 14, current_date + 70, true),
  ('d0000000-0000-4000-8000-0000000000d1', 'dddddddd-0000-4000-8000-00000000000d',
   'dddddddd-0000-4000-8000-00000000000d', 'Base 10K', current_date - 7, current_date + 49, true);

insert into public.workouts (plan_id, auth_user_id, type, distance, scheduled_date) values
  ('b0000000-0000-4000-8000-0000000000b1', 'bbbbbbbb-0000-4000-8000-00000000000b', 'easy', 6, current_date + 1),
  ('b0000000-0000-4000-8000-0000000000b1', 'bbbbbbbb-0000-4000-8000-00000000000b', 'long', 14, current_date + 3),
  ('d0000000-0000-4000-8000-0000000000d1', 'dddddddd-0000-4000-8000-00000000000d', 'tempo', 8, current_date + 2);

create function pg_temp.act_as(uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', uid, true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);
end $$;

create function pg_temp.expect_error(stmt text, expected_message text, label text) returns void
language plpgsql as $$
begin
  execute stmt;
  raise exception 'FAIL: % succeeded but should have failed (%)', label, expected_message;
exception when others then
  if sqlstate = 'P0001' and sqlerrm like 'FAIL:%' then raise; end if;
  if sqlerrm <> expected_message then
    raise exception 'FAIL: % failed with % (%), expected message %', label, sqlstate, sqlerrm, expected_message;
  end if;
end $$;

-- Every plan and workout row, as one hash. Read as the table owner.
create function pg_temp.plans_fingerprint() returns text language sql as $$
  select md5(
    coalesce((select string_agg(p::text, '|' order by p.id) from public.plans p), '')
    || '#' ||
    coalesce((select string_agg(w::text, '|' order by w.id) from public.workouts w), '')
  );
$$;

create temp table ids (key text primary key, value uuid);
create temp table codes (key text primary key, value text);
create temp table fingerprints (key text primary key, value text);

grant execute on function pg_temp.act_as(text), pg_temp.expect_error(text, text, text)
  to authenticated, anon;
grant select, insert on ids, codes to authenticated;

-- Backfill ------------------------------------------------------------------------
-- The migration ran its backfill on an empty database. Run the same function on the
-- seeded pre-M11 state.

do $$
declare
  v_created integer;
  v_group uuid;
  v_name text;
  v_mode text;
  v_settings jsonb;
  v_link_group uuid;
begin
  v_created := public.coach_groups_backfill();
  if v_created <> 2 then raise exception 'FAIL: backfill created % clubs, expected 2 (A and C)', v_created; end if;

  select id, name, plan_mode, group_settings into v_group, v_name, v_mode, v_settings
  from public.coach_groups where coach_id = 'aaaaaaaa-0000-4000-8000-00000000000a';
  if v_name <> 'My club' or v_mode <> 'group' then
    raise exception 'FAIL: A''s backfilled club is % / %', v_name, v_mode;
  end if;
  if v_settings->>'goal' <> 'distance' or v_settings->>'target_distance' <> 'half-marathon'
     or (v_settings->>'race_date')::date <> current_date + 70 or v_settings->>'level' <> 'intermediate'
     or (v_settings->>'runs_per_week')::int <> 4 then
    raise exception 'FAIL: A''s club settings were not copied from coach_group_plans: %', v_settings;
  end if;
  if (select group_id from public.coach_invites where code = 'AAAAAA') is distinct from v_group then
    raise exception 'FAIL: A''s invite did not map to the default club';
  end if;
  select group_id into v_link_group from public.coach_athlete_links
  where athlete_id = 'bbbbbbbb-0000-4000-8000-00000000000b';
  if v_link_group is distinct from v_group then
    raise exception 'FAIL: A''s active link did not map to the default club';
  end if;
  insert into ids values ('a_default', v_group);

  select id, plan_mode, group_settings into v_group, v_mode, v_settings
  from public.coach_groups where coach_id = 'cccccccc-0000-4000-8000-00000000000c';
  if v_mode <> 'individual' or v_settings is not null then
    raise exception 'FAIL: C''s backfilled club is % with settings %', v_mode, v_settings;
  end if;
  if (select group_id from public.coach_invites where code = 'CCCCCC') is distinct from v_group
     or (select group_id from public.coach_athlete_links
         where athlete_id = 'dddddddd-0000-4000-8000-00000000000d') is distinct from v_group then
    raise exception 'FAIL: C''s invite or link did not map to C''s club';
  end if;
  insert into ids values ('c_default', v_group);

  if exists (select 1 from public.coach_groups where coach_id = 'eeeeeeee-0000-4000-8000-00000000000e') then
    raise exception 'FAIL: backfill made a club for E, who has no Plan Mode';
  end if;
  if (select group_id from public.coach_invites where code = 'EEEEEE') is not null then
    raise exception 'FAIL: E''s ungrouped invite was mapped';
  end if;

  -- Re-run: nothing new.
  v_created := public.coach_groups_backfill();
  if v_created <> 0 or (select count(*) from public.coach_groups) <> 2 then
    raise exception 'FAIL: second backfill created % clubs', v_created;
  end if;
end $$;

insert into fingerprints values ('start', pg_temp.plans_fingerprint());

-- Pilot coaches work unchanged: the old code answers with the same plan, plus the club.
set local role authenticated;
select pg_temp.act_as('99999999-0000-4000-8000-000000000009');

do $$
declare
  r record;
begin
  select * into r from public.lookup_invite('aaaaaa');
  if not found then raise exception 'FAIL: pilot code AAAAAA no longer resolves'; end if;
  if r.coach_id <> 'aaaaaaaa-0000-4000-8000-00000000000a' or r.display_name <> 'Dana'
     or r.plan_mode <> 'group' or r.goal <> 'distance' or r.target_distance <> 'half-marathon'
     or r.race_date <> current_date + 70 or r.level <> 'intermediate' or r.runs_per_week <> 4 then
    raise exception 'FAIL: pilot lookup changed: %', row_to_json(r);
  end if;
  if r.group_id is distinct from (select value from ids where key = 'a_default') or r.group_name <> 'My club' then
    raise exception 'FAIL: pilot lookup group is % / %', r.group_id, r.group_name;
  end if;

  select * into r from public.lookup_invite('CCCCCC');
  if r.plan_mode <> 'individual' or r.goal is not null or r.group_name <> 'My club' then
    raise exception 'FAIL: individual lookup is %', row_to_json(r);
  end if;

  -- E has no club: Story 1.8's answer, no group.
  select * into r from public.lookup_invite('EEEEEE');
  if r.plan_mode is not null or r.group_id is not null or r.group_name is not null then
    raise exception 'FAIL: ungrouped lookup is %', row_to_json(r);
  end if;
end $$;

-- RLS owner isolation ------------------------------------------------------------------

select pg_temp.act_as('bbbbbbbb-0000-4000-8000-00000000000b');
do $$
begin
  if (select count(*) from public.coach_groups) <> 0 then
    raise exception 'FAIL: athlete B can read coach_groups';
  end if;
end $$;
select pg_temp.expect_error(
  $q$select public.create_coach_group('Mine', 'individual')$q$,
  'not a coach', 'non-coach create_coach_group');
select pg_temp.expect_error(
  $q$select public.move_athlete_to_group('bbbbbbbb-0000-4000-8000-00000000000b', (select value from ids where key = 'a_default'))$q$,
  'not a coach', 'non-coach move_athlete_to_group');

select pg_temp.act_as('cccccccc-0000-4000-8000-00000000000c');
do $$
begin
  if (select count(*) from public.coach_groups) <> 1
     or exists (select 1 from public.coach_groups where coach_id <> 'cccccccc-0000-4000-8000-00000000000c') then
    raise exception 'FAIL: coach C sees another coach''s clubs';
  end if;
end $$;
select pg_temp.expect_error(
  $q$insert into public.coach_groups (coach_id, name, plan_mode) values ('cccccccc-0000-4000-8000-00000000000c', 'X', 'individual')$q$,
  'permission denied for table coach_groups', 'client insert into coach_groups');
select pg_temp.expect_error(
  $q$update public.coach_groups set name = 'X'$q$,
  'permission denied for table coach_groups', 'client update of coach_groups');
select pg_temp.expect_error(
  $q$delete from public.coach_groups$q$,
  'permission denied for table coach_groups', 'client delete from coach_groups');
select pg_temp.expect_error(
  $q$update public.coach_athlete_links set group_id = null$q$,
  'permission denied for table coach_athlete_links', 'client update of a link''s club');
-- C cannot touch A's clubs or athletes.
select pg_temp.expect_error(
  $q$select public.get_or_create_group_invite((select value from ids where key = 'a_default'))$q$,
  'group_not_found', 'C reads A''s club invite');
select pg_temp.expect_error(
  $q$select public.update_coach_group((select value from ids where key = 'a_default'), 'Mine', 'individual')$q$,
  'group_not_found', 'C renames A''s club');
select pg_temp.expect_error(
  $q$select public.delete_coach_group((select value from ids where key = 'a_default'))$q$,
  'group_not_found', 'C deletes A''s club');
select pg_temp.expect_error(
  $q$select public.move_athlete_to_group('bbbbbbbb-0000-4000-8000-00000000000b', (select value from ids where key = 'c_default'))$q$,
  'not_linked', 'C moves A''s athlete into C''s club');

reset role;
set local role anon;
select pg_temp.expect_error(
  $q$select count(*) from public.coach_groups$q$,
  'permission denied for table coach_groups', 'anon reads coach_groups');
select pg_temp.expect_error(
  $q$select public.create_coach_group('X', 'individual')$q$,
  'permission denied for function create_coach_group', 'anon create_coach_group');

-- Create clubs with their own invites ----------------------------------------------------

reset role;
set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');

select pg_temp.expect_error(
  $q$select public.create_coach_group('   ', 'individual')$q$,
  'invalid_group_name', 'blank club name');
select pg_temp.expect_error(
  $q$select public.create_coach_group(repeat('x', 61), 'individual')$q$,
  'invalid_group_name', '61-character club name');
select pg_temp.expect_error(
  $q$select public.create_coach_group('Crew', 'relay')$q$,
  'invalid_plan_mode', 'unknown mode');
select pg_temp.expect_error(
  $q$select public.create_coach_group('Crew', 'group')$q$,
  'invalid_group_plan', 'group club without settings');
select pg_temp.expect_error(
  $q$select public.create_coach_group('Crew', 'group', 'habit', '5k', current_date - 1, 'beginner', 3)$q$,
  'race_date_in_past', 'group club with a past race');
select pg_temp.expect_error(
  $q$select public.create_coach_group('Crew', 'group', 'habit', 'marathon', current_date + 28, 'beginner', 3)$q$,
  'race_too_close', 'group club with a race too close');

do $$
declare
  v_result jsonb;
  v_again text;
begin
  v_result := public.create_coach_group('  Tuesday crew ', 'individual');
  if v_result->>'name' <> 'Tuesday crew' or v_result->>'plan_mode' <> 'individual'
     or char_length(v_result->>'code') <> 6 or v_result->>'code' = 'AAAAAA' then
    raise exception 'FAIL: create_coach_group returned %', v_result;
  end if;
  insert into ids values ('tuesday', (v_result->>'group_id')::uuid);
  insert into codes values ('tuesday', v_result->>'code');

  v_again := public.get_or_create_group_invite((v_result->>'group_id')::uuid);
  if v_again <> v_result->>'code' then
    raise exception 'FAIL: the club''s invite changed on the second read (% then %)', v_result->>'code', v_again;
  end if;

  v_result := public.create_coach_group('Half marathon', 'group', 'distance', 'half-marathon', current_date + 84, 'beginner', 3);
  insert into ids values ('half', (v_result->>'group_id')::uuid);
  insert into codes values ('half', v_result->>'code');

  if (select count(*) from public.coach_groups) <> 3 then
    raise exception 'FAIL: A sees % clubs, expected 3', (select count(*) from public.coach_groups);
  end if;
  if (select count(*) from public.coach_invites where active) <> 3 then
    raise exception 'FAIL: A has % active invites, expected one per club', (select count(*) from public.coach_invites where active);
  end if;

  -- The default club is still the oldest: the pilot code.
  if public.get_or_create_my_invite() <> 'AAAAAA' then
    raise exception 'FAIL: get_or_create_my_invite no longer returns the pilot code';
  end if;
  if (select plan_mode from public.coach_profiles) <> 'group' then
    raise exception 'FAIL: creating a second club changed A''s profile plan_mode';
  end if;
end $$;

-- Mode and settings changes apply to new joiners only --------------------------------------

select public.update_coach_group(
  (select value from ids where key = 'a_default'), 'Saturday long run', 'group',
  'speed', '10k', current_date + 56, 'advanced', 5);

do $$
declare
  r record;
begin
  select name, plan_mode, group_settings into r from public.coach_groups
  where id = (select value from ids where key = 'a_default');
  if r.name <> 'Saturday long run' or r.group_settings->>'goal' <> 'speed' then
    raise exception 'FAIL: update_coach_group did not update the club: %', row_to_json(r);
  end if;
  -- Builds without clubs read the mirror.
  if (select goal from public.coach_group_plans) <> 'speed' then
    raise exception 'FAIL: the default club''s settings were not mirrored to coach_group_plans';
  end if;
end $$;

-- Plan Mode is no longer locked for the pilot.
do $$
begin
  if public.set_plan_mode('individual') <> 'individual' then
    raise exception 'FAIL: set_plan_mode did not return the mode';
  end if;
  if (select plan_mode from public.coach_profiles) <> 'individual'
     or (select plan_mode from public.coach_groups where id = (select value from ids where key = 'a_default')) <> 'individual'
     or (select group_settings from public.coach_groups where id = (select value from ids where key = 'a_default')) is not null then
    raise exception 'FAIL: set_plan_mode(individual) did not switch the default club';
  end if;

  perform public.set_plan_mode('group');
  if (select group_settings->>'goal' from public.coach_groups where id = (select value from ids where key = 'a_default')) <> 'speed' then
    raise exception 'FAIL: switching back to group did not restore the saved settings';
  end if;
end $$;

-- Story 1.7's settings save still works and reaches the default club.
select public.save_group_plan_settings('habit', '10k', current_date + 63, 'advanced', 5);
do $$
begin
  if (select group_settings->>'goal' from public.coach_groups where id = (select value from ids where key = 'a_default')) <> 'habit' then
    raise exception 'FAIL: save_group_plan_settings did not reach the default club';
  end if;
end $$;

reset role;
do $$
declare
  v_link record;
begin
  if pg_temp.plans_fingerprint() <> (select value from fingerprints where key = 'start') then
    raise exception 'FAIL: a club mode or settings change rewrote an athlete''s plan or workouts';
  end if;
  select group_id, status, consent_version into v_link from public.coach_athlete_links
  where athlete_id = 'bbbbbbbb-0000-4000-8000-00000000000b';
  if v_link.group_id is distinct from (select value from ids where key = 'a_default') or v_link.status <> 'active' then
    raise exception 'FAIL: a club change touched athlete B''s link: %', row_to_json(v_link);
  end if;
end $$;

-- New joiners get the club's current answer; join writes the club ----------------------------

set local role authenticated;
select pg_temp.act_as('ffffffff-0000-4000-8000-00000000000f');

do $$
declare
  r record;
  v_payload jsonb;
begin
  select * into r from public.lookup_invite('AAAAAA');
  if r.goal <> 'habit' or r.group_name <> 'Saturday long run' then
    raise exception 'FAIL: a new joiner does not get the edited settings: %', row_to_json(r);
  end if;

  select * into r from public.lookup_invite((select value from codes where key = 'tuesday'));
  if r.group_id is distinct from (select value from ids where key = 'tuesday')
     or r.group_name <> 'Tuesday crew' or r.plan_mode <> 'individual' or r.goal is not null then
    raise exception 'FAIL: Tuesday crew lookup is %', row_to_json(r);
  end if;

  v_payload := public.join_coach_v2(
    (select value from codes where key = 'tuesday'), r.invite_id, r.coach_id,
    'ffffffff-0000-4000-8000-00000000000f', 2);
  if v_payload->>'status' <> 'joined'
     or (v_payload->>'group_id')::uuid is distinct from (select value from ids where key = 'tuesday') then
    raise exception 'FAIL: join_coach_v2 payload is %', v_payload;
  end if;
  if (select group_id from public.coach_athlete_links
      where athlete_id = 'ffffffff-0000-4000-8000-00000000000f' and status = 'active')
     is distinct from (select value from ids where key = 'tuesday') then
    raise exception 'FAIL: join_coach_v2 did not write the club on the link';
  end if;

  -- The athlete's coach answers with the club's mode, not the coach's default.
  select * into r from public.get_my_coach();
  if r.plan_mode <> 'individual' then
    raise exception 'FAIL: get_my_coach plan_mode is %, expected the club''s individual', r.plan_mode;
  end if;
end $$;

select pg_temp.act_as('99999999-0000-4000-8000-000000000009');
do $$
declare
  r record;
  v_payload jsonb;
begin
  select * into r from public.lookup_invite((select value from codes where key = 'half'));
  -- Story 1.3's join (1.2.6 builds) writes the club too.
  v_payload := public.join_coach(
    (select value from codes where key = 'half'), r.invite_id, r.coach_id,
    '99999999-0000-4000-8000-000000000009');
  if v_payload->>'status' <> 'joined'
     or (select group_id from public.coach_athlete_links
         where athlete_id = '99999999-0000-4000-8000-000000000009' and status = 'active')
        is distinct from (select value from ids where key = 'half') then
    raise exception 'FAIL: join_coach did not write the club on the link: %', v_payload;
  end if;
  select * into r from public.get_my_coach();
  if r.plan_mode <> 'group' then
    raise exception 'FAIL: get_my_coach plan_mode for a Group Plan club is %', r.plan_mode;
  end if;
end $$;

-- Move preserves the plan ----------------------------------------------------------------------

reset role;
create temp table b_link_before as
  select id, coach_id, athlete_id, status, consented_at, consent_version, consent_acknowledged_at
  from public.coach_athlete_links where athlete_id = 'bbbbbbbb-0000-4000-8000-00000000000b';

set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select public.move_athlete_to_group('bbbbbbbb-0000-4000-8000-00000000000b', (select value from ids where key = 'tuesday'));
select pg_temp.expect_error(
  $q$select public.move_athlete_to_group('bbbbbbbb-0000-4000-8000-00000000000b', gen_random_uuid())$q$,
  'group_not_found', 'move to a club that does not exist');
select pg_temp.expect_error(
  $q$select public.move_athlete_to_group('dddddddd-0000-4000-8000-00000000000d', (select value from ids where key = 'tuesday'))$q$,
  'not_linked', 'A moves C''s athlete');

reset role;
do $$
begin
  if (select group_id from public.coach_athlete_links where athlete_id = 'bbbbbbbb-0000-4000-8000-00000000000b')
     is distinct from (select value from ids where key = 'tuesday') then
    raise exception 'FAIL: move did not change B''s club';
  end if;
  if exists (
    select id, coach_id, athlete_id, status, consented_at, consent_version, consent_acknowledged_at
    from public.coach_athlete_links where athlete_id = 'bbbbbbbb-0000-4000-8000-00000000000b'
    except
    select * from b_link_before
  ) then
    raise exception 'FAIL: move changed more than the link''s group_id';
  end if;
  if pg_temp.plans_fingerprint() <> (select value from fingerprints where key = 'start') then
    raise exception 'FAIL: moving an athlete changed a plan or workout';
  end if;
  if (select group_id from public.coach_athlete_links where athlete_id = 'dddddddd-0000-4000-8000-00000000000d')
     is distinct from (select value from ids where key = 'c_default') then
    raise exception 'FAIL: A''s refused move changed C''s athlete';
  end if;
end $$;

-- Delete is blocked while athletes remain -----------------------------------------------------

set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select pg_temp.expect_error(
  $q$select public.delete_coach_group((select value from ids where key = 'tuesday'))$q$,
  'Move or remove its athletes first', 'delete a club with athletes');

do $$
begin
  if not exists (select 1 from public.coach_groups where id = (select value from ids where key = 'tuesday')) then
    raise exception 'FAIL: the blocked delete removed the club';
  end if;
  if not (select active from public.coach_invites where code = (select value from codes where key = 'tuesday')) then
    raise exception 'FAIL: the blocked delete turned off the club''s invite';
  end if;
end $$;

-- Move both athletes out, then the empty club goes and its code stops working.
select public.move_athlete_to_group('bbbbbbbb-0000-4000-8000-00000000000b', (select value from ids where key = 'a_default'));
select public.move_athlete_to_group('ffffffff-0000-4000-8000-00000000000f', (select value from ids where key = 'a_default'));
select public.delete_coach_group((select value from ids where key = 'tuesday'));

do $$
begin
  if exists (select 1 from public.coach_groups where id = (select value from ids where key = 'tuesday')) then
    raise exception 'FAIL: the empty club was not deleted';
  end if;
  if (select active from public.coach_invites where code = (select value from codes where key = 'tuesday')) then
    raise exception 'FAIL: the deleted club''s invite is still active';
  end if;
  if exists (select 1 from public.lookup_invite((select value from codes where key = 'tuesday'))) then
    raise exception 'FAIL: the deleted club''s code still resolves';
  end if;
  if (select plan_mode from public.coach_profiles) <> 'group' then
    raise exception 'FAIL: deleting a club changed the default club''s mirror';
  end if;
end $$;

-- A club whose only link was revoked can be deleted; the revoked link keeps no club.
reset role;
update public.coach_athlete_links
   set status = 'revoked', revoked_at = now()
 where athlete_id = '99999999-0000-4000-8000-000000000009';
set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select public.delete_coach_group((select value from ids where key = 'half'));

reset role;
do $$
begin
  if (select group_id from public.coach_athlete_links where athlete_id = '99999999-0000-4000-8000-000000000009') is not null then
    raise exception 'FAIL: the revoked link still points at the deleted club';
  end if;
  if pg_temp.plans_fingerprint() <> (select value from fingerprints where key = 'start') then
    raise exception 'FAIL: club deletes changed a plan or workout';
  end if;
end $$;

-- A coach without a Plan Mode: the first club adopts the old invite --------------------------

set local role authenticated;
select pg_temp.act_as('eeeeeeee-0000-4000-8000-00000000000e');
select pg_temp.expect_error(
  $q$select public.get_or_create_my_invite()$q$,
  'plan_mode_not_set', 'invite before any club');

do $$
declare
  v_result jsonb;
begin
  v_result := public.create_coach_group('Morning runners', 'individual');
  if v_result->>'code' <> 'EEEEEE' then
    raise exception 'FAIL: the first club did not adopt the old invite (got %)', v_result->>'code';
  end if;
  if (select plan_mode from public.coach_profiles) <> 'individual' then
    raise exception 'FAIL: the first club did not set the profile''s plan_mode';
  end if;
  if public.get_or_create_my_invite() <> 'EEEEEE' then
    raise exception 'FAIL: get_or_create_my_invite does not return the first club''s code';
  end if;

  -- Deleting the only (empty) club clears the mirror, so the setup prompt shows again.
  perform public.delete_coach_group((v_result->>'group_id')::uuid);
  if (select plan_mode from public.coach_profiles) is not null then
    raise exception 'FAIL: deleting the last club left plan_mode set';
  end if;
end $$;

reset role;

rollback;

\echo coach_groups: PASS
