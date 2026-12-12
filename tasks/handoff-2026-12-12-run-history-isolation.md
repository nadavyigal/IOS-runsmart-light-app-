# Handoff: run history kept per account (PR #328), 2026-12-12

From: Claude Code. To: Codex. Owner decisions: founder.

## Where things are
- PR: https://github.com/nadavyigal/IOS-runsmart-light-app-/pull/328
- Branch: `claude/2026-12-12-run-history-account-isolation`, head `f790ab6`, pushed, nothing local-only.
- Worktree: `/Users/nadavyigal/Developer/runsmart-ios-worktrees/2026-12-12-run-history-isolation`
- CI on `f790ab6`: all green (iOS build and unit tests, PR gate, CodeRabbit, GitGuardian). Mergeable, CLEAN.
- Local full suite on `f790ab6`: 1960 tests, 0 failed, 52 skipped (iPhone Air sim, iOS 26.5).

## The bug
TestFlight 1.3.1 (57): local run history was stored once for the whole phone and kept on sign-out, so account B saw account A's runs. App Store submission of 1.3.1 is held until a build with this fix exists.

## What the PR does
1. `Services/Production/RunSmartProductionServices.swift`: `RunSmartLocalStore` scopes 8 keys per Supabase user id (`runsmart.account.<uid>.<name>`): runs, runReports, hiddenRuns, savedRoutes, benchmarkRoutes, firstSync.reviews, healthkit.dailySnapshot, device.statuses. Signed out has its own scope `signed-out`. Other keys pass through `storageKey(_:)` unchanged.
2. Old unscoped rows (builds up to 1.3.1), founder option B: at launch they go to the account in the stored session (`supabase.auth.currentUser`); on a fresh sign-in, auth callback or sign-out first, they move to `runsmart.unassigned.*`, which nothing reads or uploads. Never overwrites an account's existing data.
3. Sign-out deletes nothing: unsynced runs (`syncedAt == nil`) come back when the same account signs in.
4. Account deletion clears only the deleted account: its 8 keys, its HealthKit anchor, its thresholds (`TrainingThresholdStore.clear(accountID:)`).
5. Codex P1 fix (`f790ab6`): `RunSmartLocalStore.withAccountPinned` sets a task-local `operationScope`, so every store read and write inside an operation (helpers and child tasks included) stays on the account that started it. 15 async calls in `Services/Supabase/SupabaseRunSmartServices.swift` that save after an await are wrapped; `rematchStoredRuns` pins itself.
6. `Services/Supabase/SupabaseSession.swift`: runs the migration and posts `.runSmartRunsDidChange` on account change.
7. Copy at `Features/Auth/EmailSignInView.swift:113`: "Your plan is saved to this account. Run history stays on this iPhone for now." (also in `Localizable.xcstrings`).
8. Tests: `IOS RunSmart appTests/RunHistoryAccountIsolationTests.swift` (13 tests). Seven older test files reset store keys through `storageKey(_:)`.

## Steps to proceed (in order)
1. Re-check PR state: `gh pr view 328 --json mergeable,statusCheckRollup,reviews,comments`. Read any new Codex or PR Steward findings on `f790ab6`. A finding that leaks data or loses runs blocks merge; other edge cases go to a follow-up issue.
2. Review tier 2 (user data): run a second-model review of the diff `origin/main...f790ab6`. Focus: any async path outside `SupabaseRunSmartServices` that saves to `RunSmartLocalStore` after an await without `withAccountPinned` (check `HealthKitSyncService`, `StravaUploadCoordinator.upload`, `Features/Secondary/SecondaryFlowView.swift` `load`, `Services/Live/LiveRunSmartServices.swift`). Wrap only those that can insert or overwrite rows; lookups that guard on an existing run id are safe.
3. Founder two-account check (the agent cannot do it: sign-in goes to the production Supabase). On a simulator or device running this branch:
   - Sign in as A, add a manual run.
   - Sign out, sign in as B: history empty.
   - Sign out, sign in as A: the run is back.
   - Optional upgrade check: install 1.3.1 (57), record a run while signed in, install this build over it, the run is still there for the same account.
4. Founder merge yes, then merge #328.
5. Release: bump build number on a release branch, archive, founder uploads and submits (no ASC upload credential for agents). Submit this build, not 1.3.1 (57).
6. After merge: update `tasks/progress.md` (six fields), and the vault: one line in `02-Products/RunSmart/RunSmart.md` Current State and one entry in `wiki-log.md` (Builder OS vault, do not commit it from this repo).

## Build and test commands
```bash
cd "/Users/nadavyigal/Developer/runsmart-ios-worktrees/2026-12-12-run-history-isolation"
export COPYFILE_DISABLE=1
xcodebuild test -project "IOS RunSmart app.xcodeproj" -scheme "IOS RunSmart app" \
  -destination "id=679F906A-68EC-40C8-BE6E-EB02604CB2A9" -derivedDataPath /tmp/rs-dd-isolation \
  COMPILATION_CACHE_ENABLE_CACHING=NO INDEX_ENABLE_DATA_STORE=NO
```
The iPhone 17e simulator hung before connecting to the test runner on 2026-12-12; the iPhone Air (`679F906A-...`) worked. First app launch on a fresh simulator sits on the splash for about 2 minutes.

## Known gaps (not in this PR)
- `RunnerWeightStore` weight is still shared per phone and cleared on any account deletion (unchanged behavior).
- Restoring run history from the Supabase `runs` table on a new phone: separate story.
- Synchronous store calls are not locked; an account switch cannot happen inside one, since both run on the main actor in practice.
