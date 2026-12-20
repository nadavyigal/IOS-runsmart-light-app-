# Next release 1.3.3: must-include, set 2026-12-20

- [ ] Store description: ship the corrected SHARE A RUN line from PR #338 ("If your run includes a map, the start and end of your route are trimmed for privacy."). 1.3.2 (62) went live with "Maps are off by default", which is not true for Share Run. Founder chose to let 1.3.2 go live and fix it here.
- [ ] Before submitting 1.3.3, open fastlane/metadata/en-US/description.txt and confirm "off by default" is gone.
- [ ] Open decision: Share Run map opt-in toggle (off by default) to match the 2026-10-27 share spec and the web privacy policy (v0/app/privacy/page.tsx:97). Founder has not decided.

# CoachRunner 1.3.1 (60), 2026-12-14

- [x] Restore owner-only server history with offline fallback and account isolation.
- [x] Correct Story, Feed and Video branding and preserve fractional workout distances.
- [x] Separate Health export permission from sync state and respect the account's connection choice.
- [x] Run the full iPhone Air suite and capture Report and Share.
- [ ] Founder verifies both phones, Apple Health, coach access and route benchmarks.
- [ ] Founder confirms the processed build, listing and screenshots before submission.

# GPS recorder isolation after PR #328, 2026-12-13

- [x] Migrate the legacy checkpoint from stored startup identity or quarantine it.
- [x] Keep one checkpoint per owner and stop GPS, cues and Live Activity on account switch.
- [x] Check ownership before recovery, finish and deletion, including after suspension.
- [x] Add account switch, deletion, Live Activity and finish-task regressions.
- [x] Run the full iOS suite on iPhone Air, iOS 26.5.

# Run history account isolation, 2026-12-12

Branch `claude/2026-12-12-run-history-account-isolation` from `origin/main` `d7dbfbe`. Worktree `/Users/nadavyigal/Developer/runsmart-ios-worktrees/2026-12-12-run-history-isolation`.
Bug: `RunSmartLocalStore` keeps every run under one device key `runsmart.runs`; ordinary sign-out keeps it; the next account sees it. Reference pattern: Resumely iOS PR #256 and `TrainingThresholdStore` (already scoped by account id).

Files:
- [x] EDIT `Services/Production/RunSmartProductionServices.swift`: store takes `accountID: () -> String?` (same source as `TrainingThresholdStore.currentAccountID`) and an injectable `UserDefaults` for tests. Per-account keys `runsmart.account.<uid>.<name>` for runs, runReports, hiddenRuns, savedRoutes, benchmarkRoutes, firstSync.reviews, healthkit.dailySnapshot, device.statuses. Signed out uses scope `signed-out`. Reset the in-memory rematch hash when the scope changes. `clearUserData()` (account delete) removes the current account's bucket.
- [x] Legacy rows: one-time move of the old device-wide keys (see decision below). Never shown to or uploaded for another account.
- [x] EDIT `Services/Supabase/SupabaseSession.swift`: on every account change (sign in, sign out), invalidate the Garmin activity cache, refresh the widget snapshot, post `.runSmartRunsDidChange` so open screens reload. Sign-out deletes nothing local: unsynced runs (`syncedAt == nil`) wait in that account's bucket and come back when it signs in again. Strava pending is already cleared on sign-out (no change).
- [x] EDIT `Features/Auth/EmailSignInView.swift:113` + `Resources/Localizable.xcstrings`: "Your plan is saved to this account. Run history stays on this iPhone for now."
- [x] NEW `IOS RunSmart appTests/RunHistoryAccountIsolationTests.swift`: A saves a run, switch to B, B sees nothing (runs, reports, hidden, routes); back to A, A sees it; unsynced run survives a switch; legacy rows go where the decision says, never to B.
- [ ] `tasks/progress.md`, `tasks/lessons.md`.

Verify: Xcode build, full unit suite, simulator: sign in A, record or add a manual run, sign out, sign in B (empty history), sign back in A (run is back).
Risks: a caller that reads the store before the session resolves would see the signed-out bucket for a moment (views reload on the change notification); HealthKit re-import into B of the same Apple Health workouts is expected and correct (those are B's phone workouts).

Decision needed (legacy rows on update):
- A. Brief as written: all existing rows go to an "unassigned" bucket nobody sees. Every TestFlight user who updates sees empty history until the server-restore story ships.
- B (recommended, founder approved 2026-12-12). Rows go to the account that is signed in when the update first runs (that person sees them today, so nobody new gets access). If nobody is signed in, they go to "unassigned". Cost: on a phone where A and B already both used 1.3.1, B keeps seeing A's old runs once; new runs are isolated.

# C8.11 Assign one workout to several athletes, 2026-12-10

Branch `feat/c8.11-multi-assign` from `origin/main` `83052c8`. Spec: plan row C8.11, v1.3 C8.11 ACs 1-6, UX spec §B.7 (B9, B10), §B.8 B9/B10 row, G9.
Server: `coach_assign_workout` in M8 (`20261209130000`), applied in production. No new migration. All-or-nothing: an `edit_conflict` on one athlete aborts the whole call.

Flow (B9, one sheet, NavigationStack-free steps): 1 Workout (template list, or "New workout" through the B2 editor in a pick mode that does not save), 2 Date (today to today + 27, like the editor), 3 Athletes (Select all, club chips when there is more than one club, rows with eligibility), 4 Review ("Add '{name}' on {date} for {n} athletes", replaces line, can't-add list, one-pace warning), then "Add for {n}". B10 result: "Added for {n}. Skipped {k}." with reasons, or "Couldn't add the workout. Nothing changed for anyone. Try again."

Eligibility before submit is a client estimate from reads the coach already has: `coach_list_athletes` (has plan), `coach_v2_roster_status` (needs latest app), workouts and runs on the date. The server re-checks and its skips are what B10 shows. Labels: no plan yet / needs the latest CoachRunner / already has your workout that day / already ran that day / has more than one workout that day / "Replaces: {workout}" / "Replaces: Rest". Result-only reasons: link_inactive, past_day, too_far.

Files:
- [ ] NEW `Services/Coach/CoachAssign.swift`: copy, `CoachAssignParams` (all keys sent), result decode, `CoachAssignSkipReason`, eligibility (pure), review summary (pure), pace warning, error map, `CoachAssignServing` + Supabase + mock, `CoachAssignModel` (`@Observable @MainActor`).
- [ ] NEW `Features/CoachMode/CoachAssignView.swift`: B9 steps, review, B10 result, offline block.
- [ ] EDIT `Features/CoachMode/CoachWorkoutEditorView.swift`: pick mode for "New workout" (no date, no save, "Use this workout").
- [ ] EDIT `Services/Coach/CoachWorkoutTemplates.swift` + `Features/CoachMode/CoachTemplatesView.swift`: turn on the B8 "Assign" swipe, open B9 with that template.
- [ ] EDIT `Features/CoachMode/CoachTabView.swift`: menu item "Workout for several athletes" (v2 only).
- [ ] EDIT `Services/Analytics/CoachV2Analytics.swift`: `coach_assign_done(added, skipped)` (v1.3 §3.8).
- [ ] EDIT `docs/coach-v2-writers.md`: row for `coach_assign_workout`.
- [ ] NEW tests `CoachAssignTests.swift` (eligibility, skip reasons, review summary, pace warning, params, result decode, model submit/offline/conflict) and `CoachAssignScreenshotTests.swift` (default + AX5).

Verify: build, full unit suite, screenshots default + AX5, simulator smoke. Reviews: `code-reviewer` + Cursor. Draft PR, `<!-- pr-precheck -->` comment. No merge.

# C8.3 Structured intervals (steps and repeats), 2026-12-09

Lane A of phase 5 (Claude Code). Spec: v1.3 C8.3 ACs 1-6, UX spec §B.5. No migration (uses `workouts.workout_structure`, server check from M6a).

VERIFY result: production has 0 workouts with `workout_structure`; the web repo writes none. The only reader is `StructuredWorkoutFactory`, which reads `{"steps":[{type, duration_seconds, pace_seconds_per_km, reps_count, rep_distance, note, description}]}`. C8.3 extends that shape: `version: 1`, `distance_meters`, pace range, `recover_kind`, `effort`, and `repeat` items with nested `steps` (one level). Repeats of run + recover also write the old `reps_count`/`rep_distance`/`note` keys so 1.2.6 clients keep a live guide.

Files:
- [x] `Services/Coach/CoachWorkoutSteps.swift` (new): step model, JSON, validation, estimate, summary, spoken text, starters.
- [x] `Services/Coach/CoachWorkoutService.swift`: draft carries steps; params write structure and summary; create params encode JSON.
- [x] `Services/StructuredWorkoutFactory.swift`: read v1 steps first, nested repeats, guide stages.
- [x] `Features/CoachMode/CoachWorkoutEditorView.swift` + new `CoachWorkoutStepsBuilder.swift`: B3 builder, B4 step sheet, preview, "{Athlete} sees:", legacy "Rebuild as steps", VoiceOver move actions. Behind `coachV2Enabled`; coach editor only.
- [x] Tests: `CoachWorkoutStepsTests.swift`.

Verify: build, full unit suite, default + AX5 screenshots of the builder, simulator smoke. Known gaps to report: drag reorder (Move up/down menu instead), athlete easy pace not yet available to the estimate.

## 2026-12-06: P4.3 Plan: My plan and Athletes

Branch `feat/p4-3-plan-athletes`, stacked on P4.2 (`feat/p4-2-coach-today`, PR #288). PR base: that branch.
Plan: `docs/plans/2026-12-06-phase4-coach-screens.md` row P4.3. Boards: CoachPlanMine, CoachPlanAthletes.
No data change, no migration. My plan stays the athlete Plan screen, unchanged.

Board to app (assumptions):
- Groups become one card each, rows inside with a divider: "Needs you" (Behind), "On track", "No plan yet" (No plan yet + Joining). Label + count on top.
- Row: monogram, name, "2 of 3 this week · Ran today", a chip only when not on track ("Missed 2", "No plan yet", "Joining"), chevron. The mixed-version line stays under the row.
- Not built (the roster has no such data or it changes behaviour): the Pain chip and doctor note (Coach Today and P4.4 carry pain), the goal line, "See all 12" collapse.
- The Athletes pill shows the count once the roster loaded: "Athletes · 14".

Files:
- [ ] NEW `Features/V2/CoachRosterViews.swift`: `CoachRosterSection` (grouping, pure, tested), `CoachRosterGroupCard`, `CoachRosterRow`; `CoachAthletesNavigation` (`@Observable @MainActor`, the Athletes path, reset when the owner changes).
- [ ] EDIT `Features/CoachMode/CoachAthleteList.swift`: roster uses the new group cards; paused, failure, skeleton, empty, NavigationLink, `coachV2` and `needsLatestApp` unchanged. Old row view removed. DEBUG roster preview loader.
- [ ] EDIT `Features/CoachMode/CoachTabView.swift`: title "Athletes"; the path comes from `CoachAthletesNavigation`.
- [ ] EDIT `App/RunSmartLiteAppShell.swift`: owns one `CoachAthletesNavigation`, passes it to both Athletes places, so My plan and back keeps the open athlete.
- [ ] EDIT `Features/V2/CoachPlanSegmentsView.swift`: optional athlete count on the Athletes pill.
- [ ] Tests: grouping, row lines and chips, navigation keeps/resets path; default + AX5 renders in `docs/qa/phase4`.

Verify: build, full unit suite (baseline 1668 passed, 0 failed), renders, code-reviewer.
What could break: the push-to-athlete open (C7.10) and the evening summary pop now write the shared path; a tab switch now keeps the open athlete too (same stack).

## 2026-12-06: P4.2 Coach Today (athletes first, then your run) + plan setup moves to Profile

Branch `feat/p4-2-coach-today` (PR #288), targeting `main` after P4.1 (PR #287) merged.
Plan: `docs/plans/2026-12-06-phase4-coach-screens.md` (PR #285). Boards: CoachToday, CoachTodayOwn, AuCoachToday.
No data change, no migration. Coach v2 gate unchanged: with v2 off a coach's Today is the athlete Today, as now.

Groups (assumption, the boards draw "need you" and "On track" only):
- Needs you today = Pain or something off, Missed today, Missed yesterday, Behind this week. Always open.
- Check in = New to review, No plan yet. Open.
- On track = On track, Rest today. Collapsed row with a count.
- Runs failed: one "Athletes" group, as now.

Files:
- [x] EDIT `Services/Coach/CoachTodaySnapshot.swift`: `CoachTodaySection` (needsYou, checkIn, onTrack, athletes) over the existing groups; row `weekLine` "0 of 3 this week, missed Tue"; day letter per day.
- [x] EDIT `Features/CoachMode/CoachTodayView.swift`: three sections, day letters over the dots, words line, Quiet 3 days as a pill inside the card (praise tags stay under it).
- [x] NEW `Features/V2/CoachTodaySection.swift`: the athletes block for the Today tab (refresh, 5 min check, analytics, push filter), plus "Set up coaching in Profile" card while no plan mode is saved.
- [x] EDIT `Features/Today/TodayTabView.swift`: coach + v2 on: athletes block first; then "Your run" and the athlete Today, only if the coach has a plan of their own.
- [x] EDIT `Features/CoachMode/CoachAthleteList.swift`, `CoachTabView.swift`: Today leaves the Athletes screen (roster + invite stay); plan-mode picker and group form leave it.
- [x] NEW `Features/V2/CoachingSetupSection.swift` + EDIT `Features/Profile/ProfileTabView.swift`: "Coaching" section with the plan-mode question and group plan settings.
- [x] EDIT `App/RunSmartLiteAppShell.swift`: coach pushes and the evening summary open Today (where Coach Today now lives).
- [x] Tests: section mapping, week line, router targets; AX5 + default renders in `docs/qa/phase4`.

Verify: build, full unit suite (baseline 1660 passed, 0 failed), renders, simulator smoke test.
## 2026-12-03: C8.15 Athlete skips or moves a coach-set workout (D1)

Stacked on C8.4 (PR #275, branch `claude/c84-coach-edit-workouts`). Draft PR with that base.
Spec: v1.3 C8.15 AC1-7, UX spec §C.5 P3, G2. Canvas: WorkoutCoach and AthleteConfirm boards.
RPC (live since Batch C, 2026-12-02): `athlete_change_coach_workout(p_id uuid, p_action text, p_new_date date default null, p_request_id uuid default null) → text` ('changed' / 'duplicate'), `supabase/migrations/20261127110000_coach_plan_locks.sql:454`. Errors: `invalid_action`, `bad_request_id` (22023), `link_inactive`, `workout_not_locked`, `v2_unavailable` (P0001), `workout_not_found` (P0002), `workout_not_editable` (past or completed row, or a past new date), `invalid_workout` detail `date` (same day or > today + 366), `date_taken`. No migration, no deploy.

Revision: the RPC takes no `p_revision` and athlete changes don't bump `coach_revision`. So the app checks it itself, the C8.4 way: the row's `coach_revision` and day as the athlete saw them travel with the change; right before the RPC the app reads the row (owner RLS). Changed revision, day or a missing row → "{Coach} just changed this workout." and a reload, nothing sent. A small window between that read and the RPC stays (documented).

Copy (spec AC2 wins over the canvas "Move it anyway?" title; canvas wins for button labels, it is newer):
- Buttons "Skip this one" / "Move to a day"; caption "{Coach} sees any change. Distance and pace are {Coach}'s call."
- Confirm "Change it anyway?" / "{Coach} set this workout. {Coach} will see the change." / "Skip it" or "Move to {Friday}" / "Keep it".
- Toast "Skipped · {Coach} will see it" or "Moved to {Fri} · {Coach} will see it" + Undo, 5 s. Athlete tag "Changed by you". Coach tag "Changed by {Athlete}" (+ " · moved from {Tue}" or " · skipped").

Files:
- [x] NEW `Services/Coach/AthleteCoachWorkoutChange.swift`: params (all keys encoded), `AthleteCoachWorkoutServing` (+ Supabase, revision read), error map, copy, `AthleteCoachWorkoutChanges` (`@Observable @MainActor`): 5 s hold with Undo, then send; a network failure stays in a UserDefaults outbox with the same `p_request_id` (the RPC answers 'duplicate' on a retry). Flushed on foreground.
- [x] NEW `Features/V2/AthleteCoachWorkoutChangeViews.swift`: actions block, free-day picker (today to +27, days with any workout not offered, AC7), confirm alert, undo toast.
- [x] EDIT `Features/Shared/WorkoutPlanActions.swift`: `athleteCoachSet(…)` items on the same component (founder decision C8.4: no second menu).
- [x] EDIT `Features/Secondary/SecondaryFlowView.swift` (`WorkoutDetailScaffold`): coach-set future row on a v2 gate shows the block under the lock reply. Solo athletes: no change.
- [x] EDIT `Models/RunSmartModels.swift`, `RunSmartSupabaseClient.swift` (`DBWorkout`), `TrainingPlanRepository.swift`: `coach_revision`, `athlete_change`, `original_date`.
- [x] EDIT `Features/V2/CoachLockViews.swift`: "Changed by you".
- [x] EDIT `Features/CoachMode/CoachAthleteDetail.swift`: "Changed by {Athlete}" on the coach's workout card (v2 read already returns both columns).
- [x] EDIT `Services/Analytics/CoachV2Analytics.swift`: `athlete_changed_coach_workout(action)`.
- [x] EDIT `Services/Supabase/SupabaseRunSmartServices.swift`: refresh after a change (cache, Watch export, plan notice). `App/RunSmartLiteAppShell.swift`: flush on foreground.

Verify:
- [x] Unit tests: params encoding, error map, revision check (stale revision, moved day, missing row → nothing sent), hold/undo/fire, outbox keeps request id, duplicate = saved, free-day list, copy, tags.
- [x] Full suite on iPhone 17 sim; screenshot test of the confirm flow.
- [x] One `code-reviewer` agent (Tier 1). Draft PR.

- Review fixes (code-reviewer, 2026-12-03): picker closes before the confirm opens (400 ms, as C8.4); a "row changed" failure hides the stale actions and keeps the message.
- [ ] Hand test with real phones (athlete skips and moves, coach sees "Changed by {Athlete}").

What could break: `DBWorkout` decode (new columns read with `try?`); a skipped workout still shows as today's run (the athlete may still run it; not changed here). Today's card keeps hiding "Skip" on coach rows; the actions live on the workout detail.

## 2026-12-03 — C8.4 Coach edits, moves and deletes upcoming workouts (built, draft PR, not merged)

Founder yes to start C8.4 (relayed 2026-12-03). Founder yes 2026-12-03: add a NEW read RPC as an unapplied migration file in this PR. Do not change v1. Applying it to production needs a separate yes.
Stacked on C8.2 (PR #273, branch `claude/c82-coach-add-workout-97fbbd`). Open this PR with base = that branch.
Spec: v1.3 C8.4 AC1-7, UX spec §B.6, §B.11 C8.4. Canvas: https://claude.ai/artifact/DNPfdk7mRTW3fwxBRYt9nH row 4 (Main: athlete plan with "Set by you" lock tags; ChipMenu: Edit / Move to / Delete; Swap / Replace sheet).

Why the migration: `coach_update_workout`, `coach_move_workout` and `coach_delete_workout` need `p_revision` = the row's `coach_revision`. `coach_get_athletes_workouts` (v1) returns no revision, source or locked, and RLS `workouts_owner_access` blocks coach reads (checked in production 2026-12-03, read-only).

- [x] Migration file (unapplied): `supabase/migrations/<ts>_coach_get_athletes_workouts_v2.sql`. Copy v1's body and consent checks from `20261122120000_workout_adherence_state.sql` (latest v1), add `source, locked, coach_edited, coach_revision, workout_structure, intensity, athlete_change, original_date`. Same grants as v1. Rollback file in `supabase/rollback/`. Run `scripts/check_migrations.py`. Mirror to web repo later.
- [x] `CoachReadService`: try v2, fall back to v1 on PGRST202 (then the coach screens are read-only, no Edit/Move/Delete).
- [x] `CoachWorkoutService`: update / move / delete params and calls; map `edit_conflict` (40001), `workout_not_editable` (completed: "{Athlete} already ran this workout, so it can't be changed."), `date_taken`.
- [x] Editor edit mode: header "Edit {weekday}'s workout", prefill from the row, AI row shows "Saving makes this your workout. RunSmart won't change it." (use `RunSmartBrand.appName`).
- [x] Day chip / day detail menu: Edit, Move to… (B5 date picker), Delete (B7 confirm; group athlete adds "Only {Athlete}'s plan changes.").
- [x] B6 on an occupied day (Replace built; Swap built but off: founder decision 2026-12-03, C8.4 ships Replace only): Swap days / Replace it / Cancel; past or completed occupants not offered.
- [x] 5 s "… · Undo" toast for move, delete, swap: no RPC until it expires (AC4).
- [x] B11 on `edit_conflict`: "This workout changed on another phone." with Load latest / Keep mine.
- [x] Coach rows: "Set by you" lock tag from v2 `locked`.
- [x] Athlete side: "Edited by {Coach}" permanent tag when `coach_edited`; deleted day shows "Rest (from {Coach})"; 48 h "Updated" pill (AC7).
- [x] Tests, full suite on iPhone 17 sim, screenshots, one code-reviewer agent, draft PR.
- Open question to raise before coding Swap: no swap RPC exists; a swap is two moves through a free day, which can fail halfway. Ask the founder whether to ship Swap or only Replace in C8.4.
- Build notes (2026-12-03): the server keeps one row per day and a delete leaves a coach rest row, so Replace, Swap and "move onto a rest day" are two RPCs each (update the target row with the workout's fields, then delete or update the other). A failed second call shows "Only part of the change saved. Check both days." and reloads. Swap is the same shape, built, hidden behind `offersSwap`.
- Not built: offline queue for edit / move / delete (they need the live revision; an offline save shows "Couldn't save. Try again"). VoiceOver keeps the undo toast for 5 s, not until dismissed (§B.9 [ASSUMPTION]). The 48 h "Updated" pill reads `workouts.updated_at`, which any write to a coach row bumps (fine for unrun rows; completed rows never show it).

## 2026-12-03 — C8.2 Coach creates a simple workout (founder OK 2026-12-03, built)

Spec: `docs/coach-mode/v2/coach-experience-v2-full-plan-v1.3.md` C8.2 (AC1-7), UX spec §B.4, §B.8 (B2 row), §B.11 C8.2.
RPC: `coach_create_workout(p_athlete, p_id, p_date, p_type, p_distance, p_duration, p_pace, p_notes, p_workout_structure, p_intensity) → integer`. Checked live in production 2026-12-03 (read-only): signature matches `supabase/migrations/20261127100000_coach_workout_locks.sql:414`. No migration, no deploy.

Files:
- [x] NEW `IOS RunSmart app/Services/Coach/CoachWorkoutService.swift`
  - `CoachWorkoutDraft` (date, type, target distance/time, pace from/to, note) with the exact §B.4 validation strings.
  - Type map: Easy→`easy`, Long→`long`, Tempo→`tempo`, Intervals→`intervals`, Recovery→`recovery`, Race→`race-pace`, Rest→`rest`.
  - Target: distance → `p_distance` km, `p_duration` null. Time → `p_distance` 0, `p_duration` minutes. Rest → 0 / null / null.
  - Text summary first in `notes` for old clients (AC4): "Easy · 6 km · 5:00–5:30 /km", blank line, then the coach's note.
  - `CoachWorkoutServing` protocol + Supabase impl + mock. Error map: network → queued; `link_inactive`/`not_coach` → link ended; `v2_unavailable` → needs latest app; `date_taken`, `workout_not_editable`, `no_active_plan`, `invalid_*`, missing RPC → "Couldn't save. Try again" style copy.
  - `CoachWorkoutOutbox` (`@Observable @MainActor`), UserDefaults, same pattern as `CoachFeedbackOutbox`: client UUID as `p_id`, so a retry never makes a second row. Flushed where feedback flushes (`CoachAthleteList.swift:273`).
- [x] NEW `IOS RunSmart app/Features/CoachMode/CoachWorkoutEditorView.swift`: B2 sheet "New workout for {Athlete}". Fields and defaults per §B.4, Save disabled until valid, Rest hides target and pace, today warning (AC5), "Discard changes?" on swipe-down, offline toast (AC3), link-ended banner with Discard (AC6). Editor model is `@Observable @MainActor`.
- [x] EDIT `Features/CoachMode/CoachAthleteDetail.swift`:
  - "Add workout" button under "This week" (date picker covers today to +27), and on the day detail of an empty future day (AC1). Occupied days show no Add (Edit comes in C8.4).
  - Queued workouts show on their day with a clock glyph and "Waiting to sync" (AC3).
  - AC7: athlete not v2 (`coach_v2_roster_status`) → button disabled with "{Athlete} needs the latest RunSmart" (brand via `RunSmartBrand.appName`).
- [x] EDIT `Services/Supabase/RunSmartSupabaseClient.swift` (`DBWorkout`: decode `coach_edited`), `Models/RunSmartModels.swift` (`WorkoutSummary.fromCoach`), `TrainingPlanRepository.swift:1635` mapping.
- [x] EDIT athlete rows: `Features/Secondary/SecondaryFlowView.swift:428` and the Today card (`Features/Today/TodayTabView.swift` ~1067): coach-created row shows "From {Coach}" (lock glyph kept); other locked rows keep "Set by {Coach}". New copy in `CoachLockCopy`.
- [x] Analytics: `coach_workout_saved(action: create, has_steps: false)` via `CoachV2Analytics`.
- No tab or Coach-tab layout change. No new dependency.

Verify:
- [x] Unit tests (new `CoachWorkoutServiceTests.swift`): validation strings and bounds, Rest hides fields, type and target mapping, text summary, params encode every key, outbox retry keeps the same id, error mapping, link-ended drop.
- [x] `xcodebuild test -scheme "IOS RunSmart app"` on iPhone 17 simulator, reusing existing DerivedData.
- [x] Simulator smoke: editor rendered on iPhone 17 sim via `CoachWorkoutEditorScreenshotTests` (default, invalid + today, rest, pending rows). Not driven through a signed-in coach session.
- [x] One `code-reviewer` agent review (Tier 1). Draft PR.

What could break:
- `DBWorkout` decode: `coach_edited` read with `try?`, so a row without it stays valid.
- Server checks the athlete's today in their time zone; the phone uses the coach's. A near-midnight date can come back `workout_not_editable`, shown as "Pick today or a later day".
- Coach side can't show the lock glyph on synced coach rows: `coach_get_athletes_workouts` doesn't return `source`/`locked`. Needs a read-RPC change later (C8.9), not in this story.
- Athlete push: none from the app. The digest (C8.16) sends it once deployed.

Decided by founder 2026-12-03: pace range. The table has one `pace` column, so: keep the two wheels from §B.4, store the midpoint in `pace` (the live-run guide uses one target), and write the full range in the text summary.
- [ ] Hand test with real phones (coach iPhone 17, athlete iPhone 13): add a workout, athlete sees "From {Coach}" after refresh.
- [ ] Next stories, each after founder yes: C8.4 (edit, move, delete), then C8.15 (athlete skip/move).

## 2026-11-22 — Debrief event + debug compare (Apple membership plan PR 3)

- [x] `RunDebriefPipeline` reports each attempt (generator, outcome, latency, error type) through a `report` closure.
- [x] PostHog `run_debrief_generated` once per debrief: `source`, `latency_ms`, `on_device_opted_in`, `on_device_ready`, `on_device_unavailable_reason`, `on_device_outcome`, `on_device_latency_ms`, `on_device_error_type`, `cloud_outcome`. No debrief text is sent.
- [x] Debug builds only: when on-device is opted in and ready, run both generators on the same run in the background and append both texts to `Documents/debrief-compare.jsonl` for the 10-run rating. Never persisted, never sent.
- [x] Tests: attempt reports, event properties with a spy, compare line encoding. Full suite.
- [x] Grok Bot review fixes (2026-11-22): `trigger` on the event; no event on a cancelled debrief; compare only for `live_run` with both generators, once per run id; `RunDebriefGenerating: Sendable`; compare helpers `#if DEBUG`; `RunDebriefSession` seam with tests.

## 2026-11-22 — On-device debrief, opt-in (Apple membership plan PR 2)

Founder chose a Settings toggle on 2026-11-22. Off by default; shown only when the app runs in English and Apple's on-device model is ready. Hebrew users never see it.
- [x] `Services/Coach/OnDeviceDebriefGenerator.swift`: availability gate (iOS 26, model ready, English), opt-in key, prompt built from `RunDebriefInput` (port of `RUN_DEBRIEF_SYSTEM_PROMPT`), `@Generable` output, 12 s timeout, `source: .onDevice`.
- [x] `PostRunDebriefModel.Source.onDevice` (`on_device`); `run_debriefs.source` is free text, nothing decodes it.
- [x] `fetchRunDebrief`: on-device first when opted in and no linked coach, then cloud, then fallback. Guests can get the on-device debrief.
- [x] Toggle "Post-run summary on this iPhone" in Run preferences (`SecondaryFlowView.swift`, `AudioCuesScaffold`).
- [x] Badge in `PostRunLearningCard` shows "AI" for any generated debrief.
- [x] Tests: opt-in off by default, prompt facts and size, source raw value, clipping, Hebrew gate (`-testLanguage he`). Full suite.
- [ ] See the toggle on a signed-in English iPhone with Apple Intelligence on, then run 10 real debriefs (not possible in the simulator: guest preview needs sign-in).
- Risk: a linked coach's context only reaches the cloud prompt, so on-device is skipped for coach-linked runners.
- [x] Grok Bot review fixes (2026-11-22): PostHog flag `runsmart-on-device-debrief` as remote kill switch (off when missing, on in Debug); on-device only for `live_run`; on-device timeout 8 s; caption says it's saved to the account; `generatorPlan` pure function with tests.
- [ ] Nadav creates the PostHog flag `runsmart-on-device-debrief` when the toggle should appear in App Store builds.

## 2026-11-19 — Live Activity pace for guided workouts

- [x] Send the current guide step’s target to the existing Live Activity.
- [x] Hide pace comparison during unpaced steps and after the guide ends. Keep the planned target during unguided runs.
- [x] Verify target transitions and payload decoding on the simulator.
- [ ] Run the physical iPhone checklist, including work-to-recovery transitions.

## 2026-11-18 — Coach Mode Story 2.3

- [x] Add the athlete list, calendar week, shared adherence rules, and a placeholder athlete destination.
- [ ] Review the athlete list and verify it against a local Supabase instance before pilot use.

## 2026-11-17 — Coach Mode Story 1.8

- [x] Athlete confirms a Group Plan, their phone generates it, then `join_coach` runs.
- [x] Migration `20261117160000_lookup_invite_group_plan.sql` is in the PR and not applied.
- [x] Replace the active plan and insert its workouts in one athlete-scoped transaction. Verify rollback in throwaway Postgres.
- [ ] Mirror `20261117163000_replace_group_training_plan.sql` before enabling the group join flow.
- [ ] Nadav reviews, mirrors the migration to the web repo, and applies it. Until then a Group Plan coach still joins like Story 1.3.

## 2026-11-17 — Coach Mode Story 3.5 follow-up

- [x] Reconcile #198 with main so the module has one Coach Mode flag. Tie AI context to the authenticated request account and add Plan and run-share copy for linked athletes.
- [ ] Re-review the new head and verify voice/report prompt handling in the web service before pilot.
- [ ] 6.1: My coach toggle depends on #193. Keep the upload policy off until 6.4.

## 2026-11-17 — Coach Mode Story 6.1

- [x] Implement route preparation, device-local sharing preference and retry, and an athlete-only write to `runs.route` and `runs.route_status`.
- [x] Verify the migration applies twice and the new SQL suite passes in throwaway embedded Postgres.
- [ ] Review Story 6.1 in #199, based on main after #193 landed.
- [ ] Mirror `20261117100000_coach_route_upload.sql` to the web migration tree at rollout. Production stays frozen.
- [ ] Keep `RouteUploadPolicy.isEnabled` false and the default preparer disabled until Story 6.4 implements privacy-zone trimming. Hold pilot invites until then.
- [ ] Story 6.2 must gate coach reads on an active link and `route_status = 'shared'`.

## 2026-11-17 — Coach Mode Story 6.4

- [x] Carry forward Cursor's endpoint trimming, stable per-run radius, and short-run status.
- [x] Decode the runs table's bigint ID when acknowledging a short-route write.
- [ ] Verify the full local app-to-Supabase flow before pilot invites. Keep Release Coach Mode off.

## 2026-11-15 — Coach Mode: make plan adherence consistent

- [x] Reproduce the missing atomic-write contract with a failing SQL test.
- [x] Add one owner-scoped transaction for run link plus workout actuals and one account-scoped retry record.
- [x] Rank candidates across a HealthKit import before any new run claims a workout.
- [x] Verify ownership, active-plan filtering, retry, and rollback on isolated Postgres.
- [x] Recover persisted links to incomplete active workouts during upgrade. A hidden or invalid incumbent still reserves the workout.
- [ ] Verify the focused iOS suite and the full signed-in device-to-database path before pilot invites.
- [ ] Add a bounded retry for cold, unpinned HealthKit imports when the active plan cannot be loaded. If an install already ran backfill, a duplicate upload-only sync does not reattempt matching after the initial plan read failed.
- [ ] Mirror the SQL migration to the web tree and coordinate its deployment ahead of the updated iOS client.

## 2026-11-16 — Coach Mode rollout

- Human Coach Mode is OFF by default. In an Xcode **Debug** run, add `-enable-coach-mode` under Scheme → Run → Arguments. Release builds (including current TestFlight archives) ignore the argument. There is no remote switch.
- Prior run completion/linking remains enabled because it is ordinary plan adherence. Existing database ownership rules and applied migrations remain in place. The flag stops coach role/link reads and user entry points.
- Production migrations are frozen. Never replay an already applied file. Read-only production migration history verified these equivalents:

| Repo file prefix | Production version | Migration |
| --- | --- | --- |
| 20261114120000 | 20261114191102 | close_cross_user_rls_leaks |
| 20261114130000 | 20261115065606 | runs_workout_link |
| 20261114210000 | 20261115065607 | coach_role_and_invites |
| 20261115091000 | 20261115173534 | coach_athlete_links |

## 2026-11-15 — Coach Mode pilot consent

- [x] Preserve the join intent through new-account onboarding.
- [x] Bind consent to the invite, coach and signed-in athlete. Return the stored link ID and consent time.
- [x] Verify the join migration twice on isolated Postgres and add its two-user tests to PR checks.
- [ ] Verify a new athlete reaches consent in the signed-in pilot app, including large Dynamic Type.
- [ ] Finish founder review of Story 1.3, then implement Story 1.5 before enabling the pilot.

## 2026-11-02 — Integrated Watch candidate

- [x] Owner reports the external tester completed beta38 testing successfully; retain as tester-reported evidence.
- [x] Reconcile PR165 with current main3c2d679, retaining iPhone improvements and project histories.
- [x] Red regression; recover Health lookup completion with persistent owner/target and safe retries.
- [x] Independent QA/race corrections; full841pass/0fail/1existing opt-in render skip.
- [x] Live ASC allocation:1.2.3(41), after complete1.2.2(40).
- [x] Push source4f20bc0 and verify signed archive, versions/signatures/HealthKit/privacy/dSYMs and actual-artifact backend HTTP200.
- [x] Owner signing approval; distribution IPA/signatures/debugging disabled/dSYMs/live backend pass.
- [x] Upload1.2.3(41); live ASC verifies Processing.
- [x] Assign exact processed build41 to Apple Watch Beta; save notes and submit external beta review: Waiting for Review, auto-notify enabled.
- [ ] Candidate41 paired Watch roundtrip and repeat-sync smoke.
- [ ] Separate public release decision after final candidate validation.

Older entries: [tasks/archive/todo-to-2026-10-29.md](archive/todo-to-2026-10-29.md).

## 2026-11-17 — Coach Mode Story 2.2

- [x] Add security-definer read RPCs for a linked athlete's plan, workouts, and run summaries. No table RLS change.
- [x] Add `CoachReadService` and `MockCoachReadService`. No coach UI.
- [ ] Nadav applies `20261117164500_coach_read_rpcs.sql` after review and mirrors it to the web repo. Do not apply it from this PR.
- [ ] Run date filter uses the UTC date of `runs.completed_at`. Confirm that before Story 2.3.
