#!/usr/bin/env bash
# THROWAWAY DATABASES ONLY. Never run against production or staging.
#
# Two-connection race test for 20261207120000_athlete_add_own_workout.sql.
# athlete_add_own_workout.sql runs in one transaction and cannot show two
# sessions waiting on each other; this script commits real rows and does.
#
# Proves the runner's add and the coach's create share the plan-day lock (key 61):
#   1. A coach create holds the day: the runner's add waits on the advisory lock,
#      then returns date_taken. One row on that day, the coach's.
#   2. The runner's add holds the day: the coach create waits on the advisory
#      lock, then raises date_taken. One row on that day, the runner's.
#   3. A plan deactivation is open: the runner's add waits on the plans row
#      (lock 2), then returns no_plan, and no row is written.
#   4. Another transaction holds the day's rest row: the runner's add does not
#      wait for it (SKIP LOCKED), returns date_taken, then fills it once free.
# Cases 1 to 3 check pg_stat_activity that the waiting connection is really
# blocked on a lock before the competing transaction commits. No fixed sleeps: each
# holder waits on a gate the script opens only after it has seen the contender's state.
#
# CI: its own row in the pr-checks.yml db matrix. Locally, run after the same
# files as athlete_add_own_workout.sql, minus that suite:
#   psql "$DB_URL" -f supabase/tests/coach_workout_locks_fixture.sql
#   psql "$DB_URL" -f <the prerequisite migrations listed in athlete_add_own_workout.sql>
#   psql "$DB_URL" -f supabase/migrations/20261127100000_coach_workout_locks.sql
#   psql "$DB_URL" -f supabase/migrations/20261207120000_athlete_add_own_workout.sql
#   DB_URL=... bash supabase/tests/athlete_add_own_workout_race.sh
# Refuses to run if auth.users is not empty. Prints "athlete_add_own_workout_race: PASS".
set -euo pipefail

: "${DB_URL:?set DB_URL to a throwaway Postgres}"
P() { psql "$DB_URL" -v ON_ERROR_STOP=1 -q -t -A "$@"; }

A=aaaaaaaa-0000-4000-8000-00000000000a
B=bbbbbbbb-0000-4000-8000-00000000000b
PLAN=b1000000-0000-4000-8000-0000000000b1
as_user() { echo "set role authenticated; select set_config('request.jwt.claims', json_build_object('sub','$1','role','authenticated')::text, false), set_config('request.jwt.claim.sub', '$1', false), set_config('request.jwt.claim.role', 'authenticated', false);"; }
AS_A=$(as_user "$A")
AS_B=$(as_user "$B")
fail() { echo "FAIL: $*" >&2; exit 1; }
# Polls up to ~10s until the connection named $1 waits on a lock (optionally of type $2).
lock_wait() {
  local i n
  for i in $(seq 1 100); do
    n=$(P -c "select count(*) from pg_stat_activity where application_name = '$1' and wait_event_type = 'Lock' ${2:+and wait_event = '$2'}")
    [ "$n" = "1" ] && return 0
    sleep 0.1
  done
  return 1
}
PC() { PGAPPNAME=$1 psql "$DB_URL" -v ON_ERROR_STOP=1 -q -t -A "${@:2}"; }
rows_on() { P -c "select count(*) from public.workouts where plan_id = '$PLAN' and scheduled_date = $1"; }
# Gate instead of fixed sleeps: race_gate holds advisory key $GATE. A holder runs its
# locking statement, then waits on $GATE before commit, so "holder waits on the gate"
# means it holds its lock. gate_open ends race_gate and lets the holder commit.
GATE=424242
HOLD="select pg_advisory_xact_lock($GATE);"
gate_close() {
  local i
  (PC race_gate -c "select pg_advisory_lock($GATE); select pg_sleep(120);" >/dev/null 2>&1 || true) &
  for i in $(seq 1 100); do
    [ "$(P -c "select count(*) from pg_locks where locktype = 'advisory' and objid = $GATE and granted")" = "1" ] && return 0
    sleep 0.1
  done
  fail "the gate was not taken"
}
gate_open() { P -c "select pg_terminate_backend(pid) from pg_stat_activity where application_name = 'race_gate'" >/dev/null; }

[ "$(P -c 'select count(*) from auth.users')" = "0" ] || fail "auth.users is not empty; run only on a blank throwaway Postgres"

P <<SQL >/dev/null
insert into auth.users (id, email, aud, role) values
  ('$A', 'coach-a@example.com', 'authenticated', 'authenticated'),
  ('$B', 'athlete-b@example.com', 'authenticated', 'authenticated');
insert into public.coach_profiles (user_id, display_name) values ('$A', 'Dana');
insert into public.coach_athlete_links (coach_id, athlete_id, status, consented_at) values ('$A', '$B', 'active', now());
insert into public.client_capabilities (user_id, coach_v2, channel) values ('$A', true, 'testflight'), ('$B', true, 'testflight');
insert into public.plans (id, profile_id, auth_user_id, title, start_date, end_date, is_active)
  values ('$PLAN', '$B', '$B', 'B plan', current_date - 7, current_date + 60, true);
SQL

T=$(mktemp -d)
trap 'gate_open 2>/dev/null || true; rm -rf "$T"' EXIT

# 1. Coach create holds the day; the runner's add waits, then returns date_taken.
D1="(current_date + 10)"
gate_close
(PC race_holder -c "begin; $AS_A select public.coach_create_workout('$B', 'c0000001-0000-4000-8000-0000000000c1', $D1, 'easy', 5); $HOLD commit;" >"$T/1a" 2>&1) &
lock_wait race_holder advisory || fail "1: the coach create did not reach the gate"
(PC race_runner -c "$AS_B select public.athlete_add_own_workout('$PLAN', $D1, 'tempo', 8);" >"$T/1b" 2>&1 || true) &
lock_wait race_runner advisory || fail "1: the runner's add did not wait on the plan-day advisory lock"
gate_open
wait
grep -qx 'date_taken' "$T/1b" || fail "1: expected date_taken, got: $(cat "$T/1b")"
[ "$(rows_on "$D1")" = "1" ] || fail "1: expected one row on the day, got $(rows_on "$D1")"
[ "$(P -c "select locked and source = 'coach' from public.workouts where plan_id = '$PLAN' and scheduled_date = $D1")" = "t" ] \
  || fail "1: the row on the day is not the coach's"
echo "1. runner's add waited for the coach create, then returned date_taken; one coach row on the day"

# 2. The runner's add holds the day; the coach create waits, then raises date_taken.
D2="(current_date + 11)"
gate_close
(PC race_holder -c "begin; $AS_B select public.athlete_add_own_workout('$PLAN', $D2, 'tempo', 8); $HOLD commit;" >"$T/2a" 2>&1) &
lock_wait race_holder advisory || fail "2: the runner's add did not reach the gate"
(PC race_coach -c "$AS_A select public.coach_create_workout('$B', 'c0000002-0000-4000-8000-0000000000c2', $D2, 'easy', 5);" >"$T/2b" 2>&1 || true) &
lock_wait race_coach advisory || fail "2: the coach create did not wait on the plan-day advisory lock"
gate_open
wait
grep -qx 'saved' "$T/2a" || fail "2: the runner's add did not return saved: $(cat "$T/2a")"
grep -q 'date_taken' "$T/2b" || fail "2: expected date_taken from the coach create, got: $(cat "$T/2b")"
[ "$(rows_on "$D2")" = "1" ] || fail "2: expected one row on the day, got $(rows_on "$D2")"
[ "$(P -c "select not locked and source = 'ai' and type = 'tempo' from public.workouts where plan_id = '$PLAN' and scheduled_date = $D2")" = "t" ] \
  || fail "2: the row on the day is not the runner's"
echo "2. coach create waited for the runner's add, then raised date_taken; one runner row on the day"

# 3. A plan deactivation is open first; the runner's add waits on the plan row, then returns no_plan.
D3="(current_date + 12)"
gate_close
(PC race_holder -c "begin; update public.plans set is_active = false where id = '$PLAN'; $HOLD commit;" >"$T/3a" 2>&1) &
lock_wait race_holder advisory || fail "3: the deactivation did not reach the gate"
(PC race_runner -c "$AS_B select public.athlete_add_own_workout('$PLAN', $D3, 'tempo', 8);" >"$T/3b" 2>&1 || true) &
lock_wait race_runner || fail "3: the runner's add was not waiting on a lock while the deactivation was open"
gate_open
wait
grep -qx 'no_plan' "$T/3b" || fail "3: expected no_plan, got: $(cat "$T/3b")"
[ "$(rows_on "$D3")" = "0" ] || fail "3: a row was written on a deactivated plan"
echo "3. runner's add waited for the open deactivation, then returned no_plan; no row written"
P -c "update public.plans set is_active = true where id = '$PLAN'" >/dev/null

# 4. Another transaction holds the day's rest row; the runner's add does not wait
#    for it while holding key 61 (lock_timeout would raise), returns date_taken and
#    leaves the row alone. Once the holder commits, the same add fills it.
D4="(current_date + 13)"
P -c "insert into public.workouts (plan_id, auth_user_id, week, day, type, distance, completed, scheduled_date)
      values ('$PLAN', '$B', 3, to_char($D4, 'Dy'), 'rest', 0, false, $D4)" >/dev/null
gate_close
(PC race_holder -c "begin; select 1 from public.workouts where plan_id = '$PLAN' and scheduled_date = $D4 for update; $HOLD commit;" >"$T/4a" 2>&1) &
lock_wait race_holder advisory || fail "4: the rest-row holder did not reach the gate"
P -c "$AS_B set lock_timeout = '1s'; select public.athlete_add_own_workout('$PLAN', $D4, 'tempo', 8);" >"$T/4b" 2>&1 \
  || fail "4: the runner's add waited on the held rest row: $(cat "$T/4b")"
grep -qx 'date_taken' "$T/4b" || fail "4: expected date_taken while the rest row is held, got: $(cat "$T/4b")"
[ "$(P -c "select type from public.workouts where plan_id = '$PLAN' and scheduled_date = $D4")" = "rest" ] \
  || fail "4: the held rest row was changed"
gate_open
wait
[ "$(P -c "$AS_B select public.athlete_add_own_workout('$PLAN', $D4, 'tempo', 8);" | tail -1)" = "saved" ] \
  || fail "4: the add did not fill the rest row once it was free"
echo "4. runner's add skipped the held rest row with date_taken, then filled it once free"

echo "athlete_add_own_workout_race: PASS"
