# Build 54 device-pass fixtures

For the founder-run TEST-PASS on **1.2.8 (54)** after TestFlight update. No Garmin rows (deferred this round).

Phones: coach = iPhone 17; athlete = iPhone 13; never iPhone (77). Bundle `com.runsmart.lite`.

## Accounts

| Fixture | Ready? | Notes |
|---|---|---|
| Coach with personal plan + linked athletes | | Prefer the same coach used on 53 (Individual Plans). Need athletes that can fill Needs you / Check in / On track. |
| Fresh coach with no personal plan and no athletes | | For empty Today / Athletes and plan-setup copy. Disposable OK. |
| Athlete with an active plan (linked to the coach above) | | Primary athlete phone session. |
| Coached athlete with no plan | | Today + Plan show Build your plan naming the coach (or "Your coach" if blank-name fixture). |
| Uncoached athlete with no plan | | Build card uses regular athlete copy. Disposable OK for one Build my plan tap. |
| Blank-name coach fixture | | Coach `display_name` empty so UI must show **Your coach** on athlete Today, Plan, and plan setup card. |

## Data on the linked athlete (coach can see)

| Fixture | Ready? | Notes |
|---|---|---|
| Pain flag on the athlete | | Seen on 53 coach Today as Needs you. Keep or recreate. |
| Missed planned workout day | | Day detail: one Planned card, Missed once, Duration first, no Actual without a counted run. |
| Run under 60 seconds on a planned day | | Day detail: Not counted; does not complete the workout. |
| Two future rest days | | Day A: coach + athlete concurrent Add (different types, same date). Day B: single-phone Add / day-taken checks. |
| Existing coach note the athlete can reply to | | For push reply routing while coach app is open. |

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
