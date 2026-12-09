# Build 54 QA report: RunSmart 1.2.8 (54)

Founder-run pass of [TEST-PASS.md](./TEST-PASS.md) on 1.2.8 (54). Fixtures: [BUILD-54-FIXTURES.md](./BUILD-54-FIXTURES.md). Previous build: [BUILD-53-QA-REPORT.md](./BUILD-53-QA-REPORT.md).

Status words: **Pass**, **Fail** (gets one fix PR from main with a test), **Blocked** (fixture or evidence missing), **Not run**, **Deferred**.

## Accounts used

| Role | Account | Phone |
|---|---|---|
| Coach with personal plan and 2 athletes | coach "Nadav" | iPhone 17 |
| Athlete with plan, linked to Nadav | `cdb42c40` | iPhone 13 |
| Coach, blank name, no plan, no plan mode, 1 athlete | `+coachblank` | either |
| Coached athlete with no plan (coach `+coachblank`) | `+athletenoplan` | either |

## Priority re-checks (fixed in #300)

| Check | Result | Notes |
|---|---|---|
| General Add opens and saves: Me | Not run | |
| General Add opens and saves: athlete (For =) | Not run | |
| General Add opens and saves: My plan | Not run | |
| Blank coach name shows **Your coach** on Today, Plan and plan setup | Not run | `+athletenoplan` |
| Concurrent Add on both phones, same rest day, leaves one workout | Not run | Uses `athlete_add_own_workout` (applied 2026-12-08) |

## Results by section

| Section | Result | Notes |
|---|---|---|
| 1. TestFlight smoke | Not run | |
| 2. Athlete account | Not run | |
| 3. Coach Today, Plan, athlete page, pain reply | Not run | |
| 3. Empty states: no-plan coach Today and Athletes | Not run | Run on `+coachblank` |
| 3. Empty states: zero-roster copy (**No athletes yet**) | Blocked | Fresh coach account skipped 2026-12-09 |
| 3. Offline banner and error retry | Not run | |
| 3. Add: log a run, plan a workout, concurrent | Not run | See priority re-checks |
| 3. Profile plan setup | Not run | Run on `+coachblank` |
| 4. Coach push routing | Not run | |
| 5. HealthKit background import | Not run | |
| 6. Garmin | Deferred | `GARMIN_CONNECT_ENABLED` off this round |

## Failures

None recorded yet.
