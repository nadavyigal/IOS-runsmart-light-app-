# Build 54 device-pass fixtures

Account labels are plus-address suffixes on the founder email; passwords are the founder's. Production plans of the three new accounts were switched off (not deleted); `is_active = true` brings one back.

For the founder-run TEST-PASS on **1.2.8 (54)** after TestFlight update. No Garmin rows (deferred this round).

Phones: coach = iPhone 17; athlete = iPhone 13; never iPhone (77). Bundle `com.runsmart.lite`.

## Accounts

| Fixture | Ready? | Notes |
|---|---|---|
| Coach with personal plan + linked athletes | yes Checked 2026-12-08: coach "Nadav", individual, 1 active plan, 2 active athletes. |
| Fresh coach with no personal plan and no athletes | Account `+coachfresh` created 2026-12-09 but its sign-in fails; founder skipped it 2026-12-09. `+coachblank` (no plan, no plan mode) covers the no-plan Today, Athletes and Profile plan setup checks. Only the zero-roster copy (**No athletes yet**) is Blocked. |
| Athlete with an active plan (linked to the coach above) | yes Checked 2026-12-08: linked athlete `cdb42c40` has an active plan. |
| Coached athlete with no plan | Account `+athletenoplan`, plan switched off, linked to `+coachblank` by SQL on 2026-12-09 (same row `join_coach_v2` writes, consent version 2). After the Your coach check, give that coach a name to cover the named case. |
| Uncoached athlete with no plan | yes 16 such accounts exist (2026-12-08); `+athletenoplan` also qualifies before it joins. |
| Blank-name coach fixture | yes Created 2026-12-09: account `+coachblank`, display_name empty, onboarding plan switched off. |

## Data on the linked athlete (coach can see)

| Fixture | Ready? | Notes |
|---|---|---|
| Pain flag on the athlete | yes `cdb42c40` has 1 open pain flag (2026-12-08). |
| Missed planned workout day | yes `cdb42c40`: 7 missed in the last 14 days (2026-12-08). |
| Run under 60 seconds on a planned day | yes `cdb42c40`: 2 such runs (2026-12-08). |
| Two future rest days | yes `cdb42c40`: 7 free days in the next 14 (2026-12-08). |
| Existing coach note the athlete can reply to | yes `cdb42c40`: 4 coach notes (2026-12-08). |

## Device / OS

| Fixture | Ready? | Notes |
|---|---|---|
| Both phones on TestFlight **1.2.8 (54)** | | Update, then Open. Record version/build from TestFlight if unsure. |
| Coach notifications on; outside quiet hours | | Run routing with RunSmart closed on coach. |
| HealthKit test path | | Signed-in connect + unique Health workout while RunSmart backgrounded; signed-out second workout; disconnect third. Separate guest/history baseline if needed. Read-only evidence for `healthkit_workout_imported` / `trigger=background` before reopen when available. |
| Network control on coach phone | | Airplane Mode + Wi-Fi off for offline banner; a way to force roster load failure for Try again (or mark Blocked if no uncached session). |

## Backend (read-only confirm before the pass)

| Check | Ready? | Notes |
|---|---|---|
| `athlete_add_own_workout` applied in production | yes | Applied 2026-12-08 on founder yes (prod ledger `20261207120000`). Concurrent Add uses the RPC. |
| `GARMIN_CONNECT_ENABLED` off | | Do not turn on. Section 6 deferred. |

## Not required this round

- QA Garmin account, watch sync, Garmin Connect / Disconnect flows.
- Web repo changes.
