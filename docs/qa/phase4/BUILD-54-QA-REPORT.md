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

### Checks (Pass / Fail / Blocked)

| Check | Result | Notes |
|---|---|---|
| 0. Confirm build 54 on device | **Pass** | Still 1.2.8 (54) on wired iPhone 13. |
| 1. Athlete Today+Plan: "Build your plan" + "Your coach" | **Fail** | Athlete email sign-in did not leave the Sign in sheet after typing `+athletenoplan` + reset password and tapping Sign in. No "don't match" banner in AX tree; password field stayed focused. Then `kAXErrorServerNotFound`. Stopped per instruction. Evidence: [01-sign-in-failed-hierarchy.txt](./build54-evidence/01-sign-in-failed-hierarchy.txt), [02-signin-stop.txt](./build54-evidence/02-signin-stop.txt). |
| 2. Athlete Add > Log a run | **Blocked** | Stopped after athlete sign-in failure. |
| 3. Athlete Build my plan | **Blocked** | Stopped after athlete sign-in failure. |
| 4. Athlete Plan a workout + day-taken | **Blocked** | Stopped after athlete sign-in failure. |
| 5. Coach My plan > Log a run | **Blocked** | Stopped after athlete sign-in failure. |
| 6. Coach Hills + day-taken | **Blocked** | Stopped after athlete sign-in failure. |
| 7. Coach Athletes > + Add For=athlete | **Blocked** | Stopped after athlete sign-in failure. |
| 8. Smoke Run+Report background/reopen | **Blocked** | Stopped after athlete sign-in failure. |
| 9. Concurrent add CI: `athlete_add_own_workout_race` | **Pass** | [run 47888056376](https://github.com/nadavyigal/IOS-runsmart-light-app-/actions/runs/47888056376) (unchanged). |

### Failures

- **Check 1 / athlete sign-in:** XCUITest filled email+password (10 dots) and tapped Sign in; session stayed on the email Sign in sheet. Not the earlier wrong-password banner. AX then lost the app window. Manual sign-in on device recommended to confirm the reset password before another automation pass.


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
| General Add opens and saves: Me | **Blocked** | UITest auth; maps to checks 2/5 above |
| General Add opens and saves: athlete (For =) | **Blocked** | UITest auth; maps to check 7 |
| General Add opens and saves: My plan | **Blocked** | UITest auth; maps to checks 5–6 |
| Blank coach name shows **Your coach** on Today, Plan and plan setup | **Blocked** | UITest auth; maps to check 1 |
| Concurrent Add on both phones, same rest day, leaves one workout | **Pass** (CI only) | Phones not used; suite `athlete_add_own_workout_race` green on [47888056376](https://github.com/nadavyigal/IOS-runsmart-light-app-/actions/runs/47888056376) |

## Results by section

| Section | Result | Notes |
|---|---|---|
| 1. TestFlight smoke | **Blocked** | Install 54 confirmed; Run/Report smoke not driven (UITest auth) |
| 2. Athlete account | **Blocked** | UITest auth |
| 3. Coach Today, Plan, athlete page, pain reply | Not run | Out of one-phone scope this pass |
| 3. Empty states: no-plan coach Today and Athletes | Not run | |
| 3. Empty states: zero-roster copy (**No athletes yet**) | Blocked | Fresh coach account skipped 2026-12-09 |
| 3. Offline banner and error retry | Not run | |
| 3. Add: log a run, plan a workout, concurrent | **Blocked** / **Pass** (CI race) | Device Add Blocked; concurrent CI Pass — see one-phone table |
| 3. Profile plan setup | Not run | |
| 4. Coach push routing | Not run | Needs two phones |
| 5. HealthKit background import | Not run | |
| 6. Garmin | Deferred | `GARMIN_CONNECT_ENABLED` off this round |
