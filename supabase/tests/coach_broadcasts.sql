-- C8.12 (M9). Club messages: owner-only tables, consent-gated reads, link end,
-- the 15-minute delete, and account deletion.
--
-- Dana (A) coaches a club. Yoni (B) is on the latest app and has consent version 2.
-- Noa (C) is linked but not v2. Maya (D) is v2 with consent version 1, so a read
-- is not stored. Ron (E) is another coach.
--
-- Raises on the first failure. Prints "coach_broadcasts: PASS" otherwise.
--
-- Refuses to run unless auth.users is empty, so it can only run on a blank
-- throwaway Postgres, never production.
--
-- Run (CI db matrix row coach_broadcasts), on a blank database, after the
-- coach_read fixture, the M11 prerequisites, M11, and this migration twice.

begin;

do $$
begin
  if exists (select 1 from auth.users) then
    raise exception 'coach_broadcasts.sql refused: auth.users is not empty.';
  end if;
  if to_regclass('public.coach_broadcasts') is null or to_regclass('public.coach_groups') is null then
    raise exception 'coach_broadcasts.sql needs M11 and M9 applied first.';
  end if;
end $$;

insert into auth.users (id, email, aud, role) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'coach-a@example.com', 'authenticated', 'authenticated'),
  ('bbbbbbbb-0000-4000-8000-00000000000b', 'athlete-b@example.com', 'authenticated', 'authenticated'),
  ('cccccccc-0000-4000-8000-00000000000c', 'athlete-c@example.com', 'authenticated', 'authenticated'),
  ('dddddddd-0000-4000-8000-00000000000d', 'athlete-d@example.com', 'authenticated', 'authenticated'),
  ('eeeeeeee-0000-4000-8000-00000000000e', 'coach-e@example.com', 'authenticated', 'authenticated');

insert into public.coach_profiles (user_id, display_name) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'Dana'),
  ('eeeeeeee-0000-4000-8000-00000000000e', 'Ron');

insert into public.coach_groups (id, coach_id, name, plan_mode) values
  ('a1000000-0000-4000-8000-0000000000a1', 'aaaaaaaa-0000-4000-8000-00000000000a', 'Tuesday crew', 'group');

insert into public.coach_athlete_links (
  coach_id, athlete_id, status, consented_at, group_id, consent_version, consent_acknowledged_at
) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'bbbbbbbb-0000-4000-8000-00000000000b', 'active', now() - interval '2 days',
   'a1000000-0000-4000-8000-0000000000a1', 2, now() - interval '2 days'),
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'cccccccc-0000-4000-8000-00000000000c', 'active', now() - interval '2 days',
   'a1000000-0000-4000-8000-0000000000a1', 1, null),
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'dddddddd-0000-4000-8000-00000000000d', 'active', now() - interval '2 days',
   'a1000000-0000-4000-8000-0000000000a1', 1, null);

insert into public.runtime_flags (key, enabled) values ('coach_v2', true)
on conflict (key) do update set enabled = true;

insert into public.client_capabilities (user_id, coach_v2, channel) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', true, 'testflight'),
  ('bbbbbbbb-0000-4000-8000-00000000000b', true, 'testflight'),
  ('cccccccc-0000-4000-8000-00000000000c', false, 'app_store'),
  ('dddddddd-0000-4000-8000-00000000000d', true, 'testflight'),
  ('eeeeeeee-0000-4000-8000-00000000000e', true, 'testflight');

create temp table ids (key text primary key, value uuid);
grant select, insert on ids to authenticated;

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

set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');

insert into ids (key, value)
select 'msg', public.send_coach_broadcast('a1000000-0000-4000-8000-0000000000a1', 'Meet at the park at 07:00');

do $$
declare
  v_recipients integer;
  v_needs integer;
  v_read integer;
  v_of integer;
  v_id uuid;
begin
  select recipients, needs_latest into v_recipients, v_needs
  from public.coach_broadcast_audience('a1000000-0000-4000-8000-0000000000a1');
  if v_recipients <> 2 or v_needs <> 1 then
    raise exception 'FAIL: audience is % recipients, % need the latest', v_recipients, v_needs;
  end if;

  select value into v_id from ids where key = 'msg';
  select read_count, recipient_count into v_read, v_of
  from public.coach_list_broadcasts('a1000000-0000-4000-8000-0000000000a1')
  where id = v_id;
  if v_read <> 0 or v_of <> 2 then
    raise exception 'FAIL: before any read, read by % of %', v_read, v_of;
  end if;
end $$;

select pg_temp.act_as('bbbbbbbb-0000-4000-8000-00000000000b');
do $$
declare
  v_id uuid;
begin
  select value into v_id from ids where key = 'msg';
  if not public.mark_coach_broadcast_read(v_id) then
    raise exception 'FAIL: consent 2 read was not recorded';
  end if;
  if (select count(*) from public.my_coach_broadcasts() where id = v_id) <> 1 then
    raise exception 'FAIL: the athlete cannot see the message';
  end if;
end $$;

select pg_temp.act_as('dddddddd-0000-4000-8000-00000000000d');
do $$
begin
  if public.mark_coach_broadcast_read((select value from ids where key = 'msg')) then
    raise exception 'FAIL: consent 1 read was recorded';
  end if;
end $$;

select pg_temp.act_as('cccccccc-0000-4000-8000-00000000000c');
do $$
begin
  if public.mark_coach_broadcast_read((select value from ids where key = 'msg')) then
    raise exception 'FAIL: a non-v2 athlete recorded a read';
  end if;
end $$;

reset role;
do $$
begin
  if (select count(*) from public.coach_broadcast_reads) <> 1 then
    raise exception 'FAIL: read rows are not consent-gated';
  end if;
end $$;

set local role authenticated;

select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
do $$
declare
  v_read integer;
  v_of integer;
begin
  select read_count, recipient_count into v_read, v_of
  from public.coach_list_broadcasts('a1000000-0000-4000-8000-0000000000a1')
  where id = (select value from ids where key = 'msg');
  if v_read <> 1 or v_of <> 2 then
    raise exception 'FAIL: read by % of %, expected 1 of 2', v_read, v_of;
  end if;
end $$;

-- Link end is a table update, so it runs as the migration owner.
-- Backdate the original message and set revoked_at a second later so the
-- "message after leave" row is strictly after the revoke in one transaction.
reset role;
update public.coach_broadcasts
   set created_at = now() - interval '2 seconds'
 where id = (select value from ids where key = 'msg');
update public.coach_athlete_links
   set status = 'revoked', revoked_at = now() - interval '1 second'
 where athlete_id = 'bbbbbbbb-0000-4000-8000-00000000000b';

set local role authenticated;
select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
do $$
declare
  v_read integer;
  v_of integer;
begin
  select read_count, recipient_count into v_read, v_of
  from public.coach_list_broadcasts('a1000000-0000-4000-8000-0000000000a1')
  where id = (select value from ids where key = 'msg');
  if v_read <> 0 or v_of <> 1 then
    raise exception 'FAIL: after the link ended, read by % of %', v_read, v_of;
  end if;
end $$;

select pg_temp.act_as('bbbbbbbb-0000-4000-8000-00000000000b');
do $$
begin
  if (select count(*) from public.my_coach_broadcasts() where id = (select value from ids where key = 'msg')) <> 1 then
    raise exception 'FAIL: a message from before the link ended disappeared';
  end if;
end $$;

select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
insert into ids (key, value)
select 'later', public.send_coach_broadcast('a1000000-0000-4000-8000-0000000000a1', 'This one is after Yoni left');

select pg_temp.act_as('bbbbbbbb-0000-4000-8000-00000000000b');
do $$
declare
  v_seen integer;
begin
  select count(*) into v_seen from public.my_coach_broadcasts();
  if v_seen <> 1 then
    raise exception 'FAIL: link end did not hide the new message (% visible)', v_seen;
  end if;
end $$;

select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select public.delete_coach_broadcast((select value from ids where key = 'later'));

reset role;
update public.coach_broadcasts
   set created_at = now() - interval '16 minutes'
 where id = (select value from ids where key = 'msg');

set local role authenticated;
select pg_temp.act_as('eeeeeeee-0000-4000-8000-00000000000e');
select pg_temp.expect_error(
  format('select public.delete_coach_broadcast(%L)', (select value from ids where key = 'msg')),
  'not_found',
  'another coach deletes');

select pg_temp.act_as('aaaaaaaa-0000-4000-8000-00000000000a');
select pg_temp.expect_error(
  format('select public.delete_coach_broadcast(%L)', (select value from ids where key = 'msg')),
  'delete_window_closed',
  'delete after 15 minutes');

select pg_temp.expect_error(
  $q$select public.send_coach_broadcast(null, '   ')$q$,
  'invalid_text',
  'blank text');

select pg_temp.act_as('bbbbbbbb-0000-4000-8000-00000000000b');
do $$
begin
  if (select count(*) from public.coach_broadcasts) <> 0 then
    raise exception 'FAIL: an athlete can select broadcasts';
  end if;
  if (select count(*) from public.coach_broadcast_reads) <> 1 then
    raise exception 'FAIL: the athlete cannot select their own read';
  end if;
end $$;

select pg_temp.expect_error(
  $q$insert into public.coach_broadcasts (coach_id, text) values ('bbbbbbbb-0000-4000-8000-00000000000b', 'nope')$q$,
  'permission denied for table coach_broadcasts',
  'client insert');

reset role;

-- Stub M7 tables when this suite runs without M7, so the guarded plan-version
-- deletes in purge_coach_data_for_deleted_account are exercised.
do $$
begin
  if to_regclass('public.coach_plan_versions') is null then
    create table public.coach_plan_versions (
      id uuid primary key default gen_random_uuid(),
      coach_id uuid not null,
      athlete_id uuid not null,
      status text not null default 'draft',
      origin text not null default 'ai',
      plan_fields jsonb not null default '{}'::jsonb,
      revision integer not null default 1
    );
  end if;
  if to_regclass('public.coach_ai_draft_usage') is null then
    create table public.coach_ai_draft_usage (
      coach_id uuid not null,
      day date not null,
      used integer not null default 0,
      primary key (coach_id, day)
    );
  end if;
  insert into public.coach_plan_versions (id, coach_id, athlete_id)
  values ('c1000000-0000-4000-8000-0000000000c1',
          'aaaaaaaa-0000-4000-8000-00000000000a',
          'bbbbbbbb-0000-4000-8000-00000000000b');
  insert into public.coach_ai_draft_usage (coach_id, day, used)
  values ('aaaaaaaa-0000-4000-8000-00000000000a', current_date, 1);
end $$;

select public.purge_coach_data_for_deleted_account('bbbbbbbb-0000-4000-8000-00000000000b');
do $$
begin
  if exists (select 1 from public.coach_broadcast_reads where athlete_id = 'bbbbbbbb-0000-4000-8000-00000000000b') then
    raise exception 'FAIL: purge left the athlete read';
  end if;
  if not exists (select 1 from public.coach_broadcasts where text = 'Meet at the park at 07:00') then
    raise exception 'FAIL: purging the athlete deleted the coach message';
  end if;
  if exists (select 1 from public.coach_plan_versions
             where athlete_id = 'bbbbbbbb-0000-4000-8000-00000000000b') then
    raise exception 'FAIL: purge as athlete left plan versions';
  end if;
end $$;

select public.purge_coach_data_for_deleted_account('aaaaaaaa-0000-4000-8000-00000000000a');
do $$
begin
  if exists (select 1 from public.coach_broadcasts)
     or exists (select 1 from public.coach_broadcast_reads)
     or exists (select 1 from public.coach_plan_versions)
     or exists (select 1 from public.coach_ai_draft_usage) then
    raise exception 'FAIL: purge left broadcasts, plan versions or AI draft usage';
  end if;
end $$;

select 'coach_broadcasts: PASS';

rollback;
