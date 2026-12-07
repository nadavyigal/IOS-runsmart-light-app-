# RunSmart 1.2.8 (53): phase 4 + HealthKit background import

Source: branch `cursor/release-phase4`, from `origin/main` da6ad88 (#274 merged after #293 and #294).

Not archived, not uploaded. Upload waits for founder yes.

## Version and build

- `MARKETING_VERSION` 1.2.7 to 1.2.8 and `CURRENT_PROJECT_VERSION` 52 to 53, in all six build configurations (app, tests, Live Activity extension; Debug and Release). The Info.plists read both from build settings.
- 1.2.6 (46) is the App Store version. 1.2.7 builds 49 to 52 went to TestFlight only; 52 is the highest build uploaded (#284). Each release so far bumped the patch number, so this is 1.2.8 with build 53.

## Included since build 52

Phase 4, coach screens ([plan](../../plans/2026-12-06-phase4-coach-screens.md), #285):
- P4.1 coach tabs, five tabs for every account (#287)
- P4.2 Coach Today on Today; plan setup moves to Profile (#288)
- P4.3 Plan: My plan and Athletes (#289)
- P4.4 athlete page and day (#290)
- P4.5 empty and error states (#292)
- P4.6 Add sheet: log a run or plan a workout (#294)

HealthKit background import (Stage 2, #293, supersedes #268): anchored import of Health workouts on observer wake, deleted-workout handling, source app tagging.

Also on main since build 52: Garmin HTTPS callback (#266), PRODUCT.md (#274), phase 4 test pass script (#295), phase 5 plan (#296).

Not included: the athlete_add_own_workout RPC (#297, open, migration not applied). P4.6 "Plan a workout" uses the client path until it lands.

## Known follow-up

- P4.6 Log a run (`SecondaryFlowView.saveManualRun`): editing the draft while a save is in flight can mark the newer draft as saved, so Cancel then discards it without the "Discard changes?" prompt. CodeRabbit minor, raised on #297 after #294 merged. Needs its own PR.

## Test script

[docs/qa/phase4/TEST-PASS.md](../phase4/TEST-PASS.md). HealthKit background delivery device checks: [docs/qa/healthkit-background-delivery-device-checklist.md](../healthkit-background-delivery-device-checklist.md).

## Validation

- `xcodebuild build` for the iPhone 17 simulator (Debug): BUILD SUCCEEDED. App and Live Activity extension both read 1.2.8 (53).
- UTC full unit suite on iPhone 17: 1,775 tests, 1,732 passed, 0 failed, 43 skipped (render tests skip without the shots folder).
