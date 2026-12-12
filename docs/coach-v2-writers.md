# Coach v2: every `workouts` / `plans` writer under the M6a and M6b lock triggers

**Story:** C8.1a (M6a, `supabase/migrations/20261127100000_coach_workout_locks.sql`) and C8.1b (M6b, `supabase/migrations/20261127110000_coach_plan_locks.sql`). **Written:** 2026-11-27.
**Checked at:** iOS `origin/main` `ae24e5e`, web `origin/main` `d0ca8c98` (read-only), production schema read-only on 2026-11-27.
**Update this file** in every story that adds a writer or changes the trigger (C8.1b, C8.5, C8.6 and later). C8.5 updated rows 1 and 4 to 8 and added the two sections at the end (2026-11-27).

## How the trigger decides

`workouts_protect_coach_rows` runs BEFORE INSERT, UPDATE and DELETE on `public.workouts`, for every row.

| Writer kind | INSERT | UPDATE of an unlocked row | UPDATE of a locked row | DELETE of a locked row |
|---|---|---|---|---|
| Coach RPC (`runsmart.coach_write = on`, non-client role) | as written | as written | as written | allowed |
| M6b athlete RPC (`runsmart.athlete_change = on`, non-client role) | lock columns reset | lock and athlete-change columns kept | only `scheduled_date`, `day`, `week`, `original_date`, `athlete_change`, `athlete_changed_at` change | raises `workout_locked` |
| Everyone else: the app as `authenticated`, the web sync, owner SQL without the setting | lock columns reset to `source='ai'`, `locked=false`, `coach_id=null`, `coach_revision=0` | unchanged behavior; only the lock and athlete-change columns are kept | planned fields, date and lock columns kept; completion fields (`completed`, `completed_at`, `actual_*`) change; **no error** | raises `workout_locked` |
| Service role (`delete_account`) | as everyone else | as everyone else | as everyone else | allowed |
| FK cascade (a plan or an auth user is deleted) | n/a | n/a | n/a | allowed |
| FK SET NULL (a coach's auth user is deleted) | n/a | `coach_id` set to null | `coach_id` set to null, all else kept | n/a |

"Planned fields" are `id, plan_id, auth_user_id, local_id, type, distance, duration, pace, notes, workout_structure, intensity, training_phase, created_at` (plus `scheduled_date, day, week` outside the athlete-change path).

A client cannot become a coach writer by setting `runsmart.coach_write` itself: the trigger ignores both settings while `current_user` is `authenticated` or `anon`. The kill switch (`runtime_flags.coach_v2`) does not change the trigger. With the flag off, coach RPCs raise `v2_unavailable` and locked rows stay protected.

## How the plans trigger decides (M6b)

`plans_protect_coach_plans` runs BEFORE INSERT, UPDATE and DELETE on `public.plans`, for every row. "Locked future rows" means workouts of that plan with `locked = true` dated on or after the owner's today (their notification time zone, else the plan's `created_in_timezone`, else UTC), counted by `coach_plan_locked_future_count`. Past locked rows never block anything.

| Writer kind | INSERT | UPDATE that keeps `is_active` | UPDATE `is_active` true to false | DELETE |
|---|---|---|---|---|
| Coach path (`runsmart.coach_write = on`, non-client role): `end_coach_link` lock release, M7 publish later | as written | as written | allowed | allowed |
| `athlete_replace_training_plan` (`runsmart.goal_change = on`, non-client role) | n/a (inserts as everyone else) | as everyone else | `plan_locked_by_coach` if published; allowed with locked future rows | n/a |
| Everyone else: the app as `authenticated`, the web sync, owner SQL without a setting | `coach_published = false`, `coach_id = null` forced | `coach_published` and `coach_id` kept from OLD, no error | `plan_locked_by_coach` if published, else `coach_workouts_present` if it has locked future rows, else allowed | `plan_locked_by_coach` if published; `coach_workouts_present` only for an active plan with locked future rows (an inactive replaced plan can be deleted) |
| Service role (`delete_account`) | as everyone else | as everyone else | as everyone else | allowed |
| FK cascade (an auth user is deleted) | n/a | n/a | n/a | allowed |
| FK SET NULL (a coach's auth user is deleted) | n/a | `coach_id` set to null, all else kept | n/a | n/a |

The same trust rule as M6a: a client that sets `runsmart.goal_change` or `runsmart.coach_write` itself is ignored (tested). The kill switch does not change the trigger.

When a coach link ends, the athlete's future locked workouts are unlocked and `coach_published` is cleared on their plans, in the same transaction. The rows stay, with `source = 'coach'` and their `coach_id` (G17). This runs from `end_coach_link` (`leave_coach`, `coach_remove_athlete`) and, for account deletion, from the `coach_links_release_locks_on_delete` trigger, because `purge_coach_data_for_deleted_account` and the auth FK cascade delete link rows without `end_coach_link`.

## Lock order (every coach write, and M6b's `end_coach_link`)

Every coach write RPC takes its locks in this order, and anything that ends a link or releases coach locks must take them in the same order, so writers can wait on each other but never deadlock:

0. The athlete's and the coach's `auth.users` rows, `FOR KEY SHARE`, in `coach_workout_gate`. The workout insert and the `athlete_plan_update_queue` upsert check foreign keys to `auth.users`, which takes `KEY SHARE` on those rows. Taken late, that deadlocks with an account delete, which holds the `auth.users` row and cascades into links, plans and workouts. Taken first, the delete waits for the coach write, or the write waits for the delete and then finds no link. `KEY SHARE` blocks only deletes and key changes of those two rows, not other coach writes or ordinary updates. The function owner `postgres` has UPDATE on `auth.users` and `rolbypassrls` (production read, 2026-11-27), so the lock works in Supabase.
1. The `coach_athlete_links` row, `FOR SHARE`, in `coach_workout_gate`. A revoke (UPDATE of `status`) waits for the coach write to commit. If the revoke committed first, the locking read finds no active row and the RPC raises `link_inactive`.
2. The `plans` row, `FOR SHARE` (`coach_create_workout`, and `coach_workout_for_write` for update / move / delete). A plan deactivation waits. If it committed first, `is_active` is re-checked under the lock: create raises `no_active_plan`, the others `workout_not_found`.
3. The `workouts` row, `FOR UPDATE` (`coach_workout_for_write`).
4. Advisory locks: key 62 (one `p_id`, create retries) and key 61 (one plan-day, one workout per day).

Update, move and delete first read the workout's athlete without a lock (`coach_workout_owner`), so they can take locks 0 and 1 before locks 2 and 3. They then check that the locked row still belongs to that athlete. `supabase/tests/coach_workout_locks_race.sh` shows each wait with real connections, including an athlete account delete during a coach create (its own row in the CI db matrix).

`supabase/rollback/release_all_coach_locks.sql` follows the same order: it locks the affected plans `FOR UPDATE` first, then updates workouts, then plans. `supabase/tests/coach_lock_release.sh` tests that (its own row in the CI db matrix).

M6b follows the same numbering:

- `leave_coach` and `coach_remove_athlete` (replaced in M6b with their full M5b bodies): lock 0 (both `auth.users` rows, `FOR KEY SHARE`), then lock 1 (the link `FOR UPDATE`), then `end_coach_link`.
- `end_coach_link`: lock 1 is held (the link UPDATE that revokes it). Then `coach_release_athlete_locks` takes lock 2 (the athlete's plans `FOR UPDATE`) and lock 3 (the workouts, by its UPDATE). No advisory lock.
- `coach_links_release_locks_on_delete`: runs inside the link delete (lock 1 held; a coach account delete already holds lock 0), then the same release (locks 2 and 3).
- `athlete_change_coach_workout`: 0 the athlete's and the active coach's `auth.users` rows (`FOR KEY SHARE`), 1 the link `FOR SHARE`, 2 the plan `FOR SHARE`, 3 the workout `FOR UPDATE`, 4 advisory keys 63 (one request id) and 61 (one plan-day).
- `athlete_replace_training_plan`: 0, 1 as above, then the Story 1.8 replace lock (advisory key 18, shared with `replace_group_training_plan`; both take it before any plan lock, so it cannot form a cycle), then 2 the active plans `FOR UPDATE` before counting. No existing workout is locked.
- `supabase/tests/coach_plan_locks_race.sh` (manual) shows the athlete RPCs wait at lock 0 holding no plan or workout lock, and a coach account delete and a plan replacement finish in either order, a deactivation waiting on a coach create counts its row, and `leave_coach` / `coach_remove_athlete` wait at lock 0 holding no link lock.

## Writers

### iOS app (`IOS RunSmart app/Services/Supabase/TrainingPlanRepository.swift`)

| # | Writer | Table and write | Under the trigger | Follow-up |
|---|---|---|---|---|
| 1 | `persistGeneratedPlan` (L489): deactivate old plans (L552, L561, L568, L575) | `plans` UPDATE `is_active=false` | Not touched by M6a. | **M6b:** blocked with `plan_locked_by_coach` / `coach_workouts_present` only when the active plan is published or has locked future rows (tested with this exact filter). A solo user or an unlocked plan works as before (AC6). **C8.5:** a published plan is refused before any write (P5 block); a linked athlete, or any plan with locked future rows, goes through `athlete_replace_training_plan` (row 18). The direct path stays for solo users and as the fallback while that RPC is not deployed (PGRST202). |
| 2 | `persistGeneratedPlan`: new plan (L583) and its workouts (L597) | `plans` INSERT, `workouts` INSERT | Workouts arrive as `source='ai'`, unlocked. | none |
| 3 | `persistGeneratedPlan` via `replace_group_training_plan` RPC (L547) | security invoker: `plans` UPDATE + INSERT, `workouts` INSERT | Same as 1 and 2. | **M6b:** replaced (same signature, still security invoker). Raises `plan_locked_by_coach` / `coach_workouts_present` with a detail and a hint before it changes anything; otherwise unchanged (tested). |
| 4 | `saveSuggestedWorkout` (L612, insert at L660) and `createRecommendationPlan` (L673) | `workouts` INSERT, `plans` INSERT | Inserted unlocked. It can add a second workout on a day that already has a locked coach row; the trigger does not prevent that. Accepted on purpose (second-model review, 2026-11-27): raising on that insert would fail whole batches from 1.2.6 clients and the web sync. | Not changed by C8.5 (follow-up: skip a day with a locked row). The flex week and chat paths do respect locks. |
| 5 | `amendWorkout` (L869) and `moveWorkout` (L885) | `workouts` UPDATE by id (`DBWorkoutUpdate`: date, day, type, distance, duration, pace, notes, workout_structure) | Unlocked: unchanged. Locked: nothing changes and the call still returns `true`. | **C8.5:** amend and move are hidden on locked rows, the amend/reschedule screens show the lock notice for a locked row, and the repository reads the row first and refuses a locked one with the `workout_locked` copy. |
| 6 | `pushWorkoutTomorrow` (L889) | two `moveWorkout` calls (the conflict, then the workout) | Unlocked: unchanged. A locked row in either position silently keeps its date. | **C8.5:** a locked row is refused (`workout_locked` copy); a locked row on the target day is never pushed aside: "That day already has a workout." |
| 7 | `removeWorkout` (L924) | `workouts` DELETE by id | Unlocked: unchanged. Locked: raises `workout_locked`, the call returns `false`. | **C8.5:** Remove is hidden on locked rows; a `workout_locked` error shows the copy, never the raw error. |
| 8 | `applyFlexWeek` (L940, updates at L975, rollback at L987) | `workouts` UPDATE (`DBWorkoutFlexUpdate`: date, day, type, distance, duration, pace, intensity) | Unlocked: unchanged. Locked rows keep their plan; the apply still marks the hash applied. | **C8.5:** locked rows and moves onto a locked row's day are skipped, from the database's lock state. The outcome is filtered before it is shown, and `coach_message` drops those changes server side. |
| 9 | `complete_run_workout` RPC (L782) | security invoker: `workouts` UPDATE of completion fields only | Completes a locked row (tested). | none |

### Web app (`Running-coach-`, read-only)

| # | Writer | Table and write | Under the trigger | Follow-up |
|---|---|---|---|---|
| 10 | `v0/lib/sync/plan-workout-sync.ts` `upsertPlans` (~L140) | `plans` upsert on `(profile_id, local_id)`, includes `is_active` | **M6b:** coach columns are kept; an upsert that sets `is_active = false` on a published plan or one with locked future rows raises, and that batch fails. Only possible for a linked athlete whose v2 coach wrote workouts (D4). | Web follow-up if web users get coaches: send `is_active` changes for such plans through `athlete_replace_training_plan`. |
| 11 | `v0/lib/sync/plan-workout-sync.ts` `upsertWorkouts` (~L210) | `workouts` upsert on `(plan_id, local_id)` with full planned and completion fields | Locked rows keep their planned fields and lock columns; completion fields are written; no error, so a batch never fails mid-way (tested). Coach-created rows have `local_id = null`, so the web never matches them. | See note below. |

Note on 11 (pre-existing, outside C8.1a, unverified in production): the only unique indexes on `workouts (plan_id, local_id)` are partial (`where local_id is not null`). On the test fixture, a bare `on conflict (plan_id, local_id)` raises 42P10 "no unique or exclusion constraint matching". If PostgREST sends the bare form, the web workout sync already fails before any trigger runs. Worth a separate check of the web sync logs.

### Server

| # | Writer | Table and write | Under the trigger | Follow-up |
|---|---|---|---|---|
| 12 | `supabase/functions/delete_account/index.ts` (L84-L85, L123, L134) | service role DELETE on `workouts` and `plans` | Allowed (service role), then FK cascades. Account deletion is never blocked (tested). | none |

**Service-role delete rule.** The trigger lets the service role delete locked rows only so that account deletion never fails. On 2026-11-27 the only service-role writer that deletes `workouts` is `delete_account` (its per-table delete loop, `index.ts:70`); the web repo has none. **Do not add other service-role deletes of `workouts`:** they would remove coach-locked rows with no check. A new server-side writer that must touch coach rows goes through a coach or athlete RPC instead.
| 13 | FK cascades: `workouts.plan_id` and `workouts.auth_user_id` are `on delete cascade` | DELETE | Allowed (trigger depth 2). Deleting an athlete account removes their locked rows and published plans (tested in both suites). | none |
| 13b | FK action: `workouts.coach_id` is `on delete set null` (deleting a coach account) | UPDATE at trigger depth 2 | `coach_id` becomes null; the row stays a locked coach row with its planned fields (tested). Every other lock column is still kept. A client statement runs at depth 1 and can never take this path. No other FK on `workouts` is SET NULL. The partial index `idx_workouts_coach_id` (and `idx_athlete_plan_update_queue_coach_id` on the queue) keeps this from scanning the table on every auth user delete. **M6b, M7 and later triggers that update `workouts` also run at depth > 1, so they must never set `coach_id` or `published_version_id` to null.** | **M6b:** deleting a coach account deletes their links (purge or cascade), which unlocks these rows (tested: purge path and direct auth delete). A row left locked with `coach_id` null by an earlier delete is unlocked when the athlete's link ends (tested). |
| 14 | `coach_create_workout`, `coach_update_workout` (every planned field required except `p_intensity`, so leaving out `p_workout_structure` errors instead of wiping it), `coach_move_workout`, `coach_delete_workout` (M6a) | `workouts` INSERT / UPDATE as the coach | The coach path. Each checks the link, `link_is_v2`, completed / past, revision and one workout per day, then writes `source='coach'`, `locked=true`, `coach_id` and `coach_revision + 1`, and upserts `athlete_plan_update_queue`. | C8.2 / C8.3 call them. |
| 15 | Nadav's SQL editor (owner role) | anything | Protected like any writer unless the script sets `runsmart.coach_write`. `supabase/rollback/release_all_coach_locks.sql` does, on purpose. | none |
| 16 | `purge_coach_data_for_deleted_account` (deletes links), `end_coach_link` (M6b version) | `workouts` UPDATE `locked = false` and `plans` UPDATE `coach_published = false` for the athlete's future rows, through `coach_release_athlete_locks` (coach path) | The coach path, so both triggers allow it. The purge reaches it through the `coach_links_release_locks_on_delete` trigger. | M7 adds draft deletion to `end_coach_link`. |
| 17 | `athlete_change_coach_workout` (M6b, D1) | `workouts` UPDATE on the athlete-change path | Only `scheduled_date`, `day`, `week`, `original_date` (first move), `athlete_change`, `athlete_changed_at` change; the row stays locked; logs `athlete_skip` / `athlete_move`; a repeated `p_request_id` returns `duplicate`, also when a retry races the original and a link end (tested, incl. `coach_plan_locks_race.sh`). Lock order: 0 auth users, 1 link, 2 plan, 3 workout, 4 advisory (see Lock order). | C8.15 calls it. |
| 18 | `athlete_replace_training_plan` (M6b, D2) | `plans` UPDATE `is_active = false` with `runsmart.goal_change`, `plans` INSERT, `workouts` INSERT | Needs the acknowledged count of locked future rows (`count_changed` otherwise); never replaces a published plan; new rows arrive as unlocked AI rows; logs `goal_change` when linked. Not gated on `link_is_v2`. Takes the `auth.users` KEY SHARE and the link first, so a concurrent coach account delete waits instead of deadlocking (race-tested). | C8.5 moves `persistGeneratedPlan` here for linked athletes. Do not also call `athlete_log_goal_change` for the same change, or the coach sees two events. |

| 19 | `athlete_add_own_workout` (`20261207120000`, P4.6 follow-up, not applied) | `workouts` INSERT of one unlocked AI row on the caller's own active plan, or UPDATE of the day's single unlocked rest row (type, distance, duration, pace, notes; structure and intensity cleared) | Security definer with an explicit owner check; never sets `runsmart.coach_write`, so the trigger resets the lock columns on the insert and the conditional update (`type = 'rest' and not locked`) skips a locked coach rest row. Takes the plan `FOR SHARE` (lock 2) and the plan-day advisory key 61 (lock 4) before the write, so it serializes with `coach_create_workout` and the two moves. Returns `saved` / `date_taken` / `no_plan` / `not_owner`. Race-tested in `supabase/tests/athlete_add_own_workout_race.sh`. | `TrainingPlanRepository.addOwnWorkout` (P4.6, #294) calls it first and falls back to its two-request client path on PGRST202 until the file is applied. |
| 20 | `coach_assign_workout` (M8 `20261209130000`, C8.11, applied 2026-12-09) | `workouts` INSERT of a coach row on a free day, or UPDATE of the day's single unlocked AI row, for up to 50 athletes in one call | The coach path (`runsmart.coach_write = on`), same as row 14: checks the kill switch, that every id is the caller's linked athlete (else the whole call fails `not_coach`), then per athlete the active link, `link_is_v2`, the active plan `FOR SHARE`, past / too far, plan-day key 61, then skips a day with a coach or locked row, a run or completed row, or more than one row. Writes `source='coach'`, `locked=true`, `coach_id`, `coach_revision + 1` and upserts `athlete_plan_update_queue` per athlete. An `edit_conflict` on any athlete aborts the whole call. | `CoachAssignModel.send` (C8.11, `Services/Coach/CoachAssign.swift`), one call per "Add for {n}". No outbox. |

No other writer was found: no Edge Function in either repo writes `workouts` or `plans` (`coach_message`, `coach_notify`, `coach_evening_summary` only read), and no other migration function writes them. `workout_adherence_state` and the coach read RPCs only read.

## One workout per day

Production has no unique index on `workouts (plan_id, scheduled_date)`. On 2026-11-27 none of the 356 rows shares a plan and day, so the rule holds in practice. M6a enforces it only on the coach path (`date_taken` from create and move, serialized with an advisory lock on plan + day). It does not add a unique index, because a 1.2.6 client or the web sync writing a duplicate would then fail mid-batch.

## C8.5: how the app and the AI respect the locks (2026-11-27)

Batch C was merged but not applied in production when C8.5 was written; it was applied on 2026-12-02 (`docs/plans/2026-12-01-coach-v2-apply-plan.md`, section 7). Every path below reads a missing `locked` / `coach_published` column, or a missing RPC, as "no lock", so solo athletes and today's schema behave as before.

| Path | What C8.5 does |
|---|---|
| `DBWorkout.locked`, `DBWorkout.source`, `DBPlan.coachPublished` | Decoded as optional; missing or null is unlocked / not published. `WorkoutSummary.coachLocked` carries the lock to the views. |
| AI request context (`CoachContext.lockedWorkoutIDs`) | Filled from the active plan's `locked = true` rows, lower-case, linked athletes only. A solo request's bytes are unchanged (tested). `openPainFlag` is sent only when true. |
| `coach_message`, chat | Reads the athlete's locked rows itself (workouts RLS, last 7 days onward, at most 60), never trusts the client's list. The prompt names them by date and type and answers a change request with "That's {Coach}'s workout." |
| `coach_message`, flex week | Reads the locked rows of the request's week, whether or not the phone sent a coach context. `validateFlexWeekResponse` and the rule-based fallback copy locked rows back, drop their changes, and revert any move onto a locked row's day (a coach rest day included). A week whose only changes touched locked rows falls back. |
| Client flex week | `CoachLockRules.respectingLocks` filters every outcome (AI, cached or deterministic) before it is shown; `applyFlexWeek` skips locked rows and moves onto their days from the database's lock state. |
| Workout detail, amend, reschedule, Today | Remove, Reschedule, Amend and Adjust Plan are hidden on a locked row, which shows "Set by {Coach}" and "That's {Coach}'s workout." (with "Read {Coach}'s note" when the row has a note). The amend and reschedule screens show the lock notice instead of the editor. Today's "Skip" is hidden on a locked row (C8.15 brings skip and move). |
| `workout_locked` from any write | "{Coach} set this workout, so it can't be changed here." [ASSUMPTION copy], as an alert. Never the raw error. |
| `plan_locked_by_coach`, goal change, Build my plan | A published plan is checked before the goal is saved and before generation. The P5 block shows: "Ask {Coach} to change your plan" with "Reply to {Coach}'s latest note" only when that coach has written a note. |
| Pain flag (G21) | The chat gets one bit, `openPainFlag`, from the phone's own flag store; the server never reads `athlete_run_flags`. Asked about the next workout while a flag is open, it answers "That's {Coach}'s workout. Your flag was sent to {Coach}. If the pain is sharp or doesn't go away, check with a doctor or physio." when that workout is locked. |

**Left for C7.9:** `persistGeneratedPlan(acknowledgedReplacedCount:)` is the seam. Until C7.9 sets it, nil sends 0, so a plan with locked future rows is refused (`count_changed`, reported as `.coachWorkoutsPresent`, no copy yet) instead of replaced without a warning. C7.9 adds the counted warning, the `count_changed` re-fetch, the group wording and the offline line.

## C8.5 AC 9: what a 1.2.6 (46) build shows against the Batch C schema

**Unverified on device.** Written from the 1.2.6 code (`4a016b4`) and the M6a/M6b triggers, 2026-11-27. The manual check in the test plan (1.2.6 build against local Supabase with Batch C) has not been run.

| Action on a locked row | What 1.2.6 does | What the athlete sees |
|---|---|---|
| Move (Reschedule: Tomorrow, In 2 days, Next week) | `moveWorkout` / `pushWorkoutTomorrow` update by id. The trigger keeps the date and raises nothing, so the call returns `true`. | The sheet closes as if it worked. After the refresh the workout is still on its old day. No message. |
| Push an unlocked workout onto a day with a locked row | The cascade "moves" the locked row (kept silently), then moves the unlocked row. | Two workouts on that day. No message. |
| Amend | Same as move: no error, nothing changes. | The sheet closes; the old values come back on refresh. |
| Remove | The delete raises `workout_locked`; `removeWorkout` returns `false`. | The tile goes from "Removing" back to "Remove Workout". The sheet stays open. No message. |
| Flex week | Updates on locked rows keep the coach's plan; the hash is marked applied. | The review says the week was adjusted; the coach rows did not change. |
| Regenerate (goal wizard, Build my plan) on a published plan or one with locked future rows | The goal is saved first, then the plan deactivation raises `plan_locked_by_coach` / `coach_workouts_present` and the generation fails as `persist_failed`. | The wizard closes as saved. Today and Plan show "We couldn't build your plan" / "Nothing was lost" / "Try again"; Try again fails the same way. The saved goal no longer matches the plan. |

Only a linked athlete whose v2 coach wrote workouts can reach any of this (D4 limits coach writes to v2 pairs), and no row is lost or overwritten: the triggers keep every coach field.
