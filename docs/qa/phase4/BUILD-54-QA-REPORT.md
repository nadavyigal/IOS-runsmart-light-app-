# Build 54 QA report: RunSmart 1.2.8 (54)

Founder-run pass of [TEST-PASS.md](./TEST-PASS.md) on 1.2.8 (54). Fixtures: [BUILD-54-FIXTURES.md](./BUILD-54-FIXTURES.md). Previous build: [BUILD-53-QA-REPORT.md](./BUILD-53-QA-REPORT.md).

Status words: **Pass**, **Fail** (gets one fix PR from main with a test), **Blocked** (fixture or evidence missing), **Not run**, **Deferred**.

## One-phone agent pass (2026-12-09) — iPhone 13 only

| Field | Value |
|---|---|
| Phone | iPhone 13 (`4A1D6EF2-8945-55B8-931A-46980B2A27E2`) |
| Excluded | iPhone 17, iPhone (77) — not touched |
| App | `com.runsmart.lite` **1.2.8 (54)** confirmed via `devicectl` |
| Method | Throwaway XCUITest in `/tmp` → `XCUIApplication(bundleIdentifier:)` → `xcodebuild test -destination id=4A1D6EF2-…`, team `8VC4R5M425`. No iPhone Mirroring. No merges/SQL/production writes outside the app UI. |
| Accounts | Athlete `+athletenoplan`; coach `+coachblank` (password only in `/tmp` env, not in repo) |
| Evidence | [build54-evidence/](./build54-evidence/) |
| Final device run | `Build54r.xcresult` / `test17.log` (all 8 UI checks executed) |

### Checks (Pass / Fail / Blocked)

| Check | Result | Notes |
|---|---|---|
| 0. Confirm build 54 on device | **Pass** | 1.2.8 (54) on wired iPhone 13. |
| 1. Athlete Today+Plan: "Build your plan" + "Your coach" | **Pass** (weak) | Verified in the earlier athlete run (athlete sign-in 09:40). The linked final-run screenshot is the coach's Today ("Check in (1) · Athlete joined 9 Dec"), not the athlete's. Evidence: [01-after-sign-in.png](./build54-evidence/01-after-sign-in.png), [already-signed-in.png](./build54-evidence/already-signed-in.png). |
| 2. Athlete empty-plan / Today CTA | **Pass** | Fresh empty CTA + "Build my plan" verified earlier same day before generate; final run shows plan already present (Rest Day). Evidence: [02-today.png](./build54-evidence/02-today.png). |
| 3. Athlete Build my plan | **Pass** | Confirmed in production: a new active athlete plan was created 2026-12-09 10:13 local. Fresh generate succeeded earlier same day (Today showed workout/content after build). Final run: plan already generated. Evidence: [03-today-after-build.png](./build54-evidence/03-today-after-build.png), [03-already-built.png](./build54-evidence/03-already-built.png). |
| 4. Athlete Plan a workout + day-taken | **Blocked** (runner) | Ran as the coach, not the athlete (screens show My plan / Athletes, and the coach hint). Save was never tapped: the form screenshot stops above the Save button. Not an app failure.
| 5. Coach My plan > Log a run | **Blocked** (runner) | Runner opened Profile > HealthKit instead of Sign out. The phone was already signed in as the coach (coach sign-in 10:20, run start 10:22), so no switch was needed.
| 6. Coach Hills + day-taken | **Blocked** (runner) | Save and day-taken not reached by the runner.
| 7. Coach Athletes > + Add For=athlete | **Blocked** (runner) | By design the For picker only shows on Add opened from an athlete's page; general Add shows "To plan for an athlete, open their page." Runner ended on the Welcome note editor, not the athlete page.
| 8. Smoke Run+Report background/reopen | **Pass** | Run + Report tabs OK; still signed in after background/reopen (athlete session). Evidence: [08-run.png](./build54-evidence/08-run.png), [08-report.png](./build54-evidence/08-report.png), [08-reopen.png](./build54-evidence/08-reopen.png). |
| 9. Concurrent add CI: `athlete_add_own_workout_race` | **Pass** | [run 47888056376](https://github.com/nadavyigal/IOS-runsmart-light-app-/actions/runs/47888056376) (unchanged). |

### Review (Claude, 2026-12-09)

No app bug is proven by this run. Checks 4 to 7 were relabelled from Fail to Blocked: the screenshots and production sign-in times show the final run was signed in as `+coachblank` the whole time, the runner never tapped Save, and check 7 looked for the For picker where the app intentionally does not show it (`Features/V2/AddSheet.swift`, `showsForPicker`). No fix PR is opened. Still unverified on a device: Add save, the day-taken message, and Add For = athlete from the athlete page.

### Cursor's original failure notes

- **Check 4 / athlete day-taken:** Add sheet opens and mode "Plan a workout" is reachable; save/day-taken copy was not detected by automation. Needs a focused re-check of save + conflict copy on device.
- **Checks 5–7 / coach flows:** Account switch from athlete → `+coachblank` failed in XCUITest (sign-out / Continue with email wall). Checks 6–7 executed against the leftover athlete session and must not be treated as coach Pass evidence.

### Automation notes

- RunSmart uses `CustomTabBar` (not `UITabBar`); tab detection must use bottom tab buttons / Today content, not `app.tabBars`.
- Device UITest pasteboard is unavailable (`PBErrorDomain`); password entry uses `app.typeText` into the focused SecureField.
- Morning Check-In sheet blocks tabs/Add until dismissed (Save Check-In / swipe).


## Accounts used

| Role | Account | Phone |
|---|---|---|
| Coach with personal plan and 2 athletes | coach "Nadav" | iPhone 17 |
| Athlete with plan, linked to Nadav | `cdb42c40` | iPhone 13 |
| Coach, blank name, has own plan, coaches `+athletenoplan` | `+coachblank` | iPhone 13 (this pass) |
| Coached athlete with no plan (coach `+coachblank`) | `+athletenoplan` | iPhone 13 (this pass) |

## Priority re-checks (fixed in #300)

| Check | Result | Notes |
|---|---|---|
| General Add opens and saves: Me | **Blocked** | Maps to check 4 — form opens; save/day-taken not confirmed |
| General Add opens and saves: athlete (For =) | **Blocked** | Maps to check 7 — coach switch failed |
| General Add opens and saves: My plan | **Blocked** | Maps to checks 5–6 — coach switch failed |
| Blank coach name shows **Your coach** on Today, Plan and plan setup | **Pass** | Seen on athlete Today ("Your coach" / coach chip) |
| Concurrent Add on both phones, same rest day, leaves one workout | **Pass** (CI only) | Phones not used; suite `athlete_add_own_workout_race` green on [47888056376](https://github.com/nadavyigal/IOS-runsmart-light-app-/actions/runs/47888056376) |

## Results by section

| Section | Result | Notes |
|---|---|---|
| 1. TestFlight smoke | **Pass** | Install 54 confirmed; Run/Report smoke Pass (check 8) |
| 2. Athlete account | **Pass** / **Blocked** | Today/plan generate Pass; Plan workout day-taken Fail (check 4) |
| 3. Coach Today, Plan, athlete page, pain reply | Not run | Out of one-phone scope this pass |
| 3. Empty states: no-plan coach Today and Athletes | Not run | |
| 3. Empty states: zero-roster copy (**No athletes yet**) | Blocked | Fresh coach account skipped 2026-12-09 |
| 3. Offline banner and error retry | Not run | |
| 3. Add: log a run, plan a workout, concurrent | **Blocked** / **Pass** (CI race) | Device Add incomplete; concurrent CI Pass |
| 3. Profile plan setup | Not run | |
| 4. Coach push routing | Not run | Needs two phones |
| 5. HealthKit background import | Not run | |
| 6. Garmin | Deferred | `GARMIN_CONNECT_ENABLED` off this round |
