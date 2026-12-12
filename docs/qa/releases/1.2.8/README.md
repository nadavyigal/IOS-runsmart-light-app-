# RunSmart 1.2.8 (54): phase 4 follow-ups for device re-test

Source: branch `cursor/release-1.2.8-54`, from `origin/main` `aa8386b` (merge of #300).

Founder yes 2026-12-08: archive and upload build **54** to TestFlight **after** production apply of `20261207120000_athlete_add_own_workout.sql` (#297). Garmin stays out of this round.

## Version and build

- `MARKETING_VERSION` stays **1.2.8**.
- `CURRENT_PROJECT_VERSION` **53 to 54**, in all six build configurations (app, tests, Live Activity extension; Debug and Release). The Info.plists read both from build settings.
- 1.2.6 (46) is the App Store version. 1.2.8 (53) is the prior TestFlight candidate from release #298. This cut is build **54**.

## Included since build 53

App code on this tip that was not in the 53 release notes as shipped follow-ups:

- **#297** `athlete_add_own_workout` RPC and SQL tests (app/repo). Production apply of `20261207120000_athlete_add_own_workout.sql` is a separate founder step before upload. Concurrent same-day Add uses the RPC once applied.
- **#299** Log a run draft race: an edit during an in-flight save stays unsaved so Cancel can still prompt.
- **#300** General Add sheet model init on presentation; blank coach name falls back to "Your coach" on Today, Plan, and the plan setup card.

Also on main since the 53 bump and already listed historically: phase 4 P4.1 to P4.6 (#287 to #294), HealthKit background import (#293), PRODUCT.md (#274), Garmin HTTPS callback (#266), Garmin worker pause record (#291).

## Out of this round

- **Garmin Connect device pass.** `GARMIN_CONNECT_ENABLED` stays off. TEST-PASS section 6 is **deferred** for build 54 (see [TEST-PASS.md](../phase4/TEST-PASS.md) and [BUILD-54-FIXTURES.md](../../phase4/BUILD-54-FIXTURES.md)).

## QA artifacts

- Incomplete 53 pass report: [BUILD-53-QA-REPORT.md](../../phase4/BUILD-53-QA-REPORT.md)
- Fixtures for the 54 device pass: [BUILD-54-FIXTURES.md](../../phase4/BUILD-54-FIXTURES.md)
- Script: [TEST-PASS.md](../phase4/TEST-PASS.md)

## Validation (fill after local archive)

- [ ] `xcodebuild` / Fastlane archive reads 1.2.8 (54) for app and Live Activity extension
- [ ] `scripts/verify-release-backend.py` against the archived app
- [ ] Upload to TestFlight succeeded
- [ ] App Store Connect shows build 54 processed (when visible)

## Build 55 (2026-12-09)

Source: `origin/main` `b51db0c` (merge of #306). `CURRENT_PROJECT_VERSION` 54 to 55 in all six configurations; `MARKETING_VERSION` stays 1.2.8.

- **Adds since 54:** #306, Log a run Save stays off after a successful save until a field changes, so a second tap no longer logs a duplicate run (build 54 QA check 5). #304 is docs only.
- **Validation:** Release archive reads 1.2.8 (55); `scripts/verify-release-backend.py` passed (production host, auth settings 200, Apple and email sign-in on); `xcodebuild -exportArchive` upload succeeded 2026-12-09 11:53. App Store Connect warns that from April 2027 uploads need the iOS 27 SDK (Xcode 27).
- **QA:** build 54 passed every phase 4 check except the duplicate save, now fixed and covered by `AddSheetTests`. No new device pass needed for 55 beyond a launch smoke.
