# Coach v2: production apply plan for Batch C and #264 (2026-12-01)

**Status 2026-12-02 15:10 Israel time: Batch C is applied** (founder: "yes, apply batch c").
M6a is prod `20261127100000 coach_workout_locks`, M6b is prod `20261127110000 coach_plan_locks`
in the migration ledger (first recorded as `20261202130811` and `20261202131005`; re-versioned to
match the repo files later on 2026-12-02, ledger rows only, no schema change).
Results are in section 7. #264 (digest deploy, Vault URL, cron) is still NOT done and needs
its own yes from section 6.

"Coach" here is the HUMAN coach (Coach Mode). It is unrelated to the AI coach.

## 0. Production state, checked 2026-12-01 16:21 Israel time (read-only SQL, project `dxqglotcyirxzyqaxqln`)

| Item | Value |
|---|---|
| Last applied migrations | `20261126140919 coach_display_name`, `20261126100423 coach_notify_triggers` |
| Batch C applied? | No. `workouts` has none of `locked`, `source`, `coach_id`. `plans` has neither `coach_published` nor `coach_id`. `athlete_plan_update_queue` does not exist. |
| Triggers on `workouts` / `plans` | only `update_workouts_updated_at`, `update_plans_updated_at` |
| Batch C dependencies present | `link_is_v2`, `is_active_coach_of`, `notification_time_zone_ok`, `end_coach_link`, `replace_group_training_plan` (all exist). `coach_athlete_today` does not exist yet; M6a creates it. |
| Runtime flags | `coach_v2 = true`, `coach_v2_push = true`, `coach_v2_ai = true` |
| Active coach links | 2 (the pilot pair) |
| Data size | 356 workouts, 15 plans (9 active), 0 plan days with two workouts |
| Edge functions | `coach_message` v17, `coach_notify` v5, `coach_evening_summary` v5, `delete_account` v8. `athlete_plan_update_digest` is NOT deployed. |
| Cron jobs | `coach_notify_flush` (every minute), `coach_evening_summary_hourly`. No digest cron. `garmin-worker-drain` is no longer in `cron.job` (paused today by another session; not touched here). |
| Vault secret names | `coach_notify_secret`, `coach_notify_url`, `coach_evening_summary_url` |
| Extensions | `pg_cron 1.6.4`, `pg_net 0.19.5` |
| Web mirror | Both Batch C files on web `origin/main` (`v0/supabase/migrations/`) are byte-identical to iOS `main`. |

Re-run section 1.2 on the day. If any value above changed, stop and re-read this plan.

## 1. Batch C (M6a + M6b): coach locks

### 1.1 What it does

- **M6a** `supabase/migrations/20261127100000_coach_workout_locks.sql` (C8.1a). Adds 9 columns to
  `workouts` (`source`, `locked`, `coach_id`, `coach_revision`, `published_version_id`,
  `coach_edited`, `athlete_change`, `athlete_changed_at`, `original_date`) with constant
  defaults, so existing rows read `source='ai'`, `locked=false` with no row rewrite. Creates
  `athlete_plan_update_queue` (no client access), the 4 coach write RPCs
  (`coach_create_workout`, `coach_update_workout`, `coach_move_workout`,
  `coach_delete_workout`), helpers including `coach_athlete_today`, and the trigger
  `workouts_protect_coach_rows`.
- **M6b** `supabase/migrations/20261127110000_coach_plan_locks.sql` (C8.1b). Adds
  `plans.coach_published` and `plans.coach_id`. Creates the trigger `plans_protect_coach_plans`,
  `athlete_change_coach_workout`, `athlete_replace_training_plan`, the lock release helper,
  `coach_links_release_locks_on_delete`, and replaces `end_coach_link`, `leave_coach`,
  `coach_remove_athlete` and `replace_group_training_plan` (same signatures).

**What gets locked on day one: nothing.** A row is locked only when a coach RPC writes it.
No shipped app calls those RPCs yet (the coach editor is C8.2). So right after the apply,
0 workouts are locked and 0 plans are coach-published, and every trigger lets every
existing writer through unchanged.

### 1.2 Pre-checks (read-only, run on the day)

```sql
-- A. Nothing of Batch C exists yet (expect 0, 0, null, 2 rows of triggers)
select
  (select count(*) from information_schema.columns
     where table_schema='public' and table_name='workouts'
       and column_name in ('locked','source','coach_id','coach_revision')) as workouts_cols,
  (select count(*) from information_schema.columns
     where table_schema='public' and table_name='plans'
       and column_name in ('coach_published','coach_id')) as plans_cols,
  to_regclass('public.athlete_plan_update_queue')::text as queue,
  (select json_agg(tgname) from pg_trigger
     where tgrelid in ('public.workouts'::regclass,'public.plans'::regclass)
       and not tgisinternal) as triggers;

-- B. Last migration is still 20261126140919 (expect it first)
select version, name from supabase_migrations.schema_migrations order by version desc limit 3;

-- C. Dependencies exist (expect 5 names)
select proname from pg_proc
where pronamespace='public'::regnamespace
  and proname in ('link_is_v2','is_active_coach_of','notification_time_zone_ok',
                  'end_coach_link','replace_group_training_plan');

-- D. No plan has two workouts on one day (expect 0)
select count(*) from (select plan_id, scheduled_date from public.workouts
                      group by 1,2 having count(*) > 1) d;

-- E. Nobody is writing right now (expect few or none; pick a quiet minute)
select count(*) from public.workouts where updated_at > now() - interval '15 minutes';
```

Also check by hand: the file you apply is the one on iOS `main` (sha256 starts
`e48c1d6087b2e011` for M6a, `348b46258525c077` for M6b, checked 2026-12-01).

### 1.3 Does shipped 1.2.6 (46) break once Batch C exists?

Short answer: **no, not on day one.** The triggers only act on locked rows, coach-published
plans and the new columns. With 0 locks, 1.2.6 reads and writes exactly as today.

Once a coach locks a workout (after C8.2 ships), a 1.2.6 athlete linked to that coach sees
silent no-ops: move and amend "work" but the old values come back on refresh; remove fails
with no message; regenerate fails as "We couldn't build your plan". No row is lost. The full
table is in `docs/coach-v2-writers.md` section "C8.5 AC 9". It is **unverified on device**
(open check AC9, section 3). Only a v2 pair can create locks (D4), and today the only v2
pair is the pilot pair on build 51, so real 1.2.6 users cannot reach this.

### 1.4 Apply order

Pick a quiet time (suggestion, not verified: after 22:00 Israel time, when the pilot coach
is not editing). Have both rollback files open first.

1. Run the pre-checks in 1.2. Stop if any differs.
2. Apply **M6a** `20261127100000_coach_workout_locks.sql` (Supabase MCP `apply_migration`
   with name `coach_workout_locks`, or the SQL editor). Production records its own
   timestamp, as with earlier batches.
3. Run verification 1.5 part A. Stop and roll back M6a if it fails.
4. Apply **M6b** `20261127110000_coach_plan_locks.sql` (name `coach_plan_locks`).
5. Run verification 1.5 part B.
6. Open the app on both pilot phones (build 51): Today, Plan, coach roster load. Regenerate
   a plan on a solo test account still works.

Both files are idempotent (`if not exists`, `create or replace`, triggers dropped and
recreated), so a re-run after a partial failure is safe.

### 1.5 Verification SQL

```sql
-- Part A, after M6a (expect 9, 'public.athlete_plan_update_queue', true, 4, 0)
select
  (select count(*) from information_schema.columns
     where table_schema='public' and table_name='workouts'
       and column_name in ('source','locked','coach_id','coach_revision','published_version_id',
                           'coach_edited','athlete_change','athlete_changed_at','original_date')) as cols,
  to_regclass('public.athlete_plan_update_queue')::text as queue,
  exists (select 1 from pg_trigger where tgname='workouts_protect_coach_rows') as trigger_ok,
  (select count(*) from pg_proc where pronamespace='public'::regnamespace
     and proname in ('coach_create_workout','coach_update_workout',
                     'coach_move_workout','coach_delete_workout')) as rpcs,
  (select count(*) from public.workouts where locked) as locked_rows;

-- Part B, after M6b (expect 2, true, true, 2, 0)
select
  (select count(*) from information_schema.columns
     where table_schema='public' and table_name='plans'
       and column_name in ('coach_published','coach_id')) as plan_cols,
  exists (select 1 from pg_trigger where tgname='plans_protect_coach_plans') as plans_trigger,
  exists (select 1 from pg_trigger where tgname='coach_links_release_locks_on_delete') as link_trigger,
  (select count(*) from pg_proc where pronamespace='public'::regnamespace
     and proname in ('athlete_change_coach_workout','athlete_replace_training_plan')) as athlete_rpcs,
  (select count(*) from public.plans where coach_published) as published_plans;

-- Both: no client role can touch the queue (expect 0 rows)
select grantee, privilege_type from information_schema.role_table_grants
where table_schema='public' and table_name='athlete_plan_update_queue'
  and grantee in ('anon','authenticated');

-- Both: security advisors show nothing new for the Batch C objects
-- (Supabase MCP get_advisors, type security)
```

### 1.6 Rollback

Full runbook: `docs/coach-v2-rollback.md` section "Batch C".

1. **First choice, always: flip the flag**, not the schema.
   `update public.runtime_flags set enabled = false where key = 'coach_v2';`
   Coach and athlete lock RPCs then raise `v2_unavailable`. Existing locks stay enforced.
2. **Schema rollback, only while 0 rows are locked** (expect `locked_rows = 0` and
   `published_plans = 0` from 1.5). Order matters: M6b first, then M6a.
   - `supabase/rollback/20261127110000_coach_plan_locks.sql`
   - `supabase/rollback/20261127100000_coach_workout_locks.sql`
   Both keep the new columns, the queue table and their rows. They drop triggers and RPCs and
   restore the M5b `end_coach_link` and the Story 1.8 `replace_group_training_plan`.
3. **If rows are locked and must be freed:** `supabase/rollback/release_all_coach_locks.sql`
   (owner role, SQL editor). Unlocks, deletes nothing, prints counts.

Do not roll back while locks exist unless you want those rows exposed to the AI, 1.2.6
and the web sync.

### 1.7 Risk

| Risk | Likelihood | Effect | Guard |
|---|---|---|---|
| `alter table` waits on a lock while a user writes `workouts` | low (356 rows, constant defaults, no rewrite) | a few seconds of waiting | quiet time, pre-check E |
| A trigger blocks a writer it should not | low, 0 locks on day one; local suites passed 2026-11-27 (`coach_workout_locks.sql`, `coach_plan_locks.sql`, `kill_switch.sql`, race 7/7) | a failed save | 1.4 step 6, flag, rollback |
| `replace_group_training_plan` replacement changes group behavior | low, same signature and body plus one early check | group plan rebuild error | rollback restores Story 1.8 body |
| 1.2.6 silent no-ops on locked rows | none until C8.2 creates locks | confusing UI for that athlete | AC9 device check before C8.2 ships |
| Account deletion blocked | very low; service role and FK cascades pass both triggers (tested) | delete_account fails | rollback |

Tier: this is a migration, so **Tier 2** under the review policy. The migrations were
reviewed in their own PRs (Codex twice, second model); this plan adds no code.

## 2. PR #264: `athlete_plan_update_digest` (C8.16)

### 2.1 Depends on Batch C?

**Yes, on M6a.** The function reads, claims and deletes rows in
`public.athlete_plan_update_queue`, which M6a creates. Deployed before M6a, every cron run
would fail with `queue_read_failed` (HTTP 500 every 2 minutes). It does not need M6b.
Deploy it after 1.5 part A passes. It sends nothing until a coach RPC queues a change, so
before C8.2 ships it runs empty.

### 2.2 Secrets it needs (names only)

Set by Supabase: `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`.
Shared with `coach_notify` (already set for that function, so already in the project's
function secrets): `COACH_NOTIFY_SECRET`, `APNS_KEY_ID`, `APNS_TEAM_ID`,
`APNS_PRIVATE_KEY`, `APNS_BUNDLE_ID`. Unverified that each is still present today; check
with `supabase secrets list --project-ref dxqglotcyirxzyqaxqln` (it prints names and
hashes only).

New Vault secret for the cron (pattern of `coach_notify_url`): `athlete_plan_update_digest_url`,
value `https://dxqglotcyirxzyqaxqln.supabase.co/functions/v1/athlete_plan_update_digest`.

### 2.3 Deploy command (from the iOS repo root, on `main`)

```bash
supabase functions deploy athlete_plan_update_digest --no-verify-jwt --project-ref dxqglotcyirxzyqaxqln
```

`--no-verify-jwt` is correct: the function checks the `x-coach-notify-secret` header itself
and refuses everything else (401). Its only caller is the cron.

### 2.4 Cron schedule SQL (every 2 minutes, same shape as `coach_notify_flush`)

```sql
-- 1. URL in Vault (one time)
select vault.create_secret(
  'https://dxqglotcyirxzyqaxqln.supabase.co/functions/v1/athlete_plan_update_digest',
  'athlete_plan_update_digest_url');

-- 2. The job
select cron.schedule(
  'athlete_plan_update_digest_2min',
  '*/2 * * * *',
  $$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets
            where name = 'athlete_plan_update_digest_url'),
    headers := jsonb_build_object('Content-Type', 'application/json',
      'x-coach-notify-secret', (select decrypted_secret from vault.decrypted_secrets
                                where name = 'coach_notify_secret')),
    body := '{}'::jsonb,
    timeout_milliseconds := 30000)
  where exists (select 1 from vault.decrypted_secrets where name = 'coach_notify_secret');
  $$
);
```

### 2.5 Verification

```sql
-- Job exists and is active
select jobid, jobname, schedule, active from cron.job
where jobname = 'athlete_plan_update_digest_2min';

-- Last runs succeeded (wait 5 minutes after scheduling)
select status, start_time at time zone 'Asia/Jerusalem' as israel_time, return_message
from cron.job_run_details
where jobid = (select jobid from cron.job where jobname = 'athlete_plan_update_digest_2min')
order by start_time desc limit 3;

-- HTTP result of the calls (expect status_code 200)
select status_code, left(content::text, 120) as body, created at time zone 'Asia/Jerusalem'
from net._http_response order by created desc limit 3;
```

Expected body while the queue is empty: `{"run": ...}` with zero sent. Also check the
function logs (Supabase MCP `get_logs`, service `edge-function`) show no
`athlete_plan_update_digest_error`. A real end-to-end push is only possible after C8.2
(or one owner-only SQL call to `coach_create_workout` for the pilot pair, which is a
separate yes).

### 2.6 Rollback

1. Stop sends without touching code: `coach_v2_push` to false. The function then keeps
   every queued batch and sends nothing.
2. Remove the cron: `select cron.unschedule('athlete_plan_update_digest_2min');`
3. Optional: `supabase functions delete athlete_plan_update_digest --project-ref dxqglotcyirxzyqaxqln`
   and `delete from vault.secrets where name = 'athlete_plan_update_digest_url';`

Unschedule the cron **before** rolling back M6a, or the cron starts failing.

## 3. Open checks

| Check | What | Status | When |
|---|---|---|---|
| **AC9 device check** (C8.5) | Run a 1.2.6 (46) build against local Supabase with Batch C and one locked row; confirm the table in `docs/coach-v2-writers.md` "C8.5 AC 9" (move, amend, remove, flex week, regenerate). | Not run. The table is written from code only. | Before C8.2 ships (that is when real locks appear). Not needed before the Batch C apply. |
| **Build 51 checks** | Push delivery (passed 2026-11-26 19:24-19:27), kill-switch drill (passed 19:32-20:23). Still open: one fresh-notification tap while the app is open, not separately proven (`tasks/progress.md` 2026-11-26). | Partly open. | Any time; low risk. Re-run the notification tap check on the next build that has C8.15. |
| **Post-apply smoke on build 51** | After Batch C: Today, Plan, roster, regenerate on a solo account, coach note push. | Not run (nothing applied). | Same session as the apply, step 1.4.6. |

## 4. Next stories

All four are in `docs/coach-mode/v2/coach-experience-v2-full-plan-v1.3.md` (lines ~879-990)
and `docs/coach-experience-v2-plan.md` (R3 rows). C8.1a, C8.1b, C8.5 and C8.16 are merged.

**C7.9 Goal change with a counted warning (D2).** Size M, no migration (uses M6b's
`athlete_replace_training_plan`). A linked v2 athlete with k > 0 locked future workouts
who changes goal, race, date or runs per week, or taps Build my plan, sees "{Coach} set
your plan. Changing your goal replaces {k} workouts {Coach} set, and {Coach} will see the
change." On "Change anyway" the app calls the RPC with k; `count_changed` re-fetches k and
shows the warning again; k = 0 saves through the RPC with no warning; a coach-published
plan shows C8.5's block instead; offline shows "Changing your plan needs a connection."
Files: `Features/Goals/GoalWizardView.swift`, the Plan "Build my plan" CTA,
`Services/Supabase/TrainingPlanRepository.swift` (`persistGeneratedPlan`,
`acknowledgedReplacedCount:` seam left by C8.5). Today that seam sends 0, so after
Batch C a v2 athlete with locked rows cannot regenerate at all; C7.9 closes that.

**C8.15 Athlete skips or moves a coach workout (D1).** Size M, no migration (uses M6b's
`athlete_change_coach_workout`). On a locked future workout of a v2 link, the athlete gets
"Skip this one" and "Move to another day" behind the confirm "{Coach} set this workout.
Change it anyway? {Coach} will see the change.", sent through the outbox with the 5 s undo
toast. Tags "Changed by you" / "Changed by {Athlete}" / "moved from {day}"; the row stays
locked against the AI; distance, steps and pace stay read-only; the picker hides past and
taken days, and `date_taken` shows "That day already has a workout." Files: the workout
detail sheet and Today/Plan rows under `Features/`, the outbox, a new
`athleteChangeCoachWorkout` call next to the C8.5 lock code; coach side shows the C7.2
"new" marker and the C7.6 count, no instant push.

**C8.2 Coach creates a simple workout.** Size M, no migration, UX gate spec §B.4,
§B.8-§B.11 (ready). From athlete detail, an empty future day offers "Add workout", which
opens the B2 editor; validation uses the exact §B.4 strings; Save calls
`coach_create_workout` through the outbox ("Waiting to sync" chip, offline toast); the
athlete sees "From {Coach}"; `notes` carries a text summary so 1.2.6 can read it; a
non-v2 athlete disables the button with "{Athlete} needs the latest RunSmart". Files: new
`CoachWorkoutEditorView.swift` and `CoachWorkoutService.swift` under
`Features/CoachMode/`, the athlete Plan/Today rows. This is the first story that creates
real locks, so it needs Batch C applied, #264 deployed (the athlete push), and the AC9
check done.

**C8.7 Coach reviews, edits and publishes a plan.** Size L, Opus (high), R4+, needs
migration **M7** (`coach_plan_versions`, not written) and depends on C8.6 (AI drafts) and
C8.4 (edit, move, delete UI). Draft review screen with "Draft · {Athlete} can't see this",
a publish summary sheet, and `coach_publish_plan_version` in one transaction that writes
locked workouts, archives the previous version, deletes the athlete's pending
`athlete_plan_update_queue` row (C8.16 AC2) and sends exactly one push. Files: new draft
and publish views under `Features/CoachMode/`, the M7 migration, rollback and web mirror.
Not R3; it waits for the founder's stop/go after TF-2.

**Recommended order:**

1. Apply Batch C (M6a then M6b), then deploy #264 and its cron, in one quiet session.
2. **C7.9** first: it fixes the regenerate dead end the moment any lock exists.
3. **C8.15**: the athlete's legal way to change a coach workout.
4. Run the **AC9 device check**.
5. **C8.2**, then C8.4, then **TF-2** with the pilot pair.
6. **C8.7** only after TF-2 stop/go, with C8.6 and M7 before it.

`docs/coach-experience-v2-plan.md` row 9 lists "C8.15, then C7.9". I put C7.9 first
because C8.5 left the `persistGeneratedPlan` seam sending 0, which blocks regenerate for
any v2 athlete with a locked row. Either order works if both land before C8.2.

## 5. What is unverified

- Function secrets for #264 (names) are assumed present because `coach_notify` works; not
  listed today.
- The quiet-time window is a suggestion; no traffic data was read.
- AC9 behavior of 1.2.6 against locks is from code reading only.

## 6. The exact yes for each production step

| Step | Say exactly |
|---|---|
| Apply M6a | "yes, apply M6a coach_workout_locks to production" |
| Apply M6b | "yes, apply M6b coach_plan_locks to production" |
| Vault URL secret | "yes, create the vault secret athlete_plan_update_digest_url" |
| Deploy #264 | "yes, deploy athlete_plan_update_digest to production" |
| Schedule cron | "yes, schedule the athlete_plan_update_digest 2-minute cron" |
| Any rollback | "yes, roll back <name>" (name the file or the cron) |

One yes covers one row. A yes for M6a does not cover M6b.

## 7. Apply log, 2026-12-02

| Time (Israel) | Step | Result |
|---|---|---|
| 14:57 and 15:06 | Pre-checks 1.2 | Last migration `20261126140919`; no Batch C objects; 5 dependencies present; 0 duplicate plan days; 0 workout writes in the last 15 minutes; file sha256 matches `origin/main` |
| 15:08 | Apply M6a | success, recorded as `20261202130811 coach_workout_locks` |
| 15:09 | Verify M6a | 9 new `workouts` columns; `athlete_plan_update_queue` exists, RLS on, 0 policies, no anon or authenticated grant; trigger `workouts_protect_coach_rows` present; 0 locked rows of 356; all 12 function bodies match the file (md5 of `prosrc`) |
| 15:10 | Apply M6b | success, recorded as `20261202131005 coach_plan_locks`; `coach_athlete_events` columns and kind check confirmed first |
| 15:11 | Verify M6b | 2 new `plans` columns; triggers `plans_protect_coach_plans` and `coach_links_release_locks_on_delete` present; 0 published plans of 15; all 11 function bodies match the file; anon can execute none of the new functions; internal helpers are not executable by authenticated |
| 15:12 | Security advisors | Nothing new beyond expected: the queue table "RLS enabled, no policy" (INFO, intended) and the 7 client RPCs listed as callable by signed-in users (intended). No new anon or search_path finding |
| later 2026-12-02 | Ledger re-version (another session, founder: "fix the Batch C migration version mismatch") | ledger rows changed to `20261127100000` and `20261127110000` to match the repo files; applied SQL checked against `origin/main` first (md5 match, 629 and 598 lines, comments and blank lines ignored); no schema change. Do not re-apply or rename the files |

Not verified: the 1.4 step 6 app smoke on the pilot phones (build 51), and no write through
the new triggers was exercised in production. Header comments of both files were trimmed in
the applied SQL; the code is byte-identical (checked by function body hash).
