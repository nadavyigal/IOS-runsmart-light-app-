# Phase 4 QA report: RunSmart 1.2.8 (53)

**Status: incomplete.** Most of `docs/qa/phase4/TEST-PASS.md` was not executed on device. This is a handoff for review, not a ship sign-off.

**Founder decisions recorded 2026-12-08:** accept incomplete 53 evidence; ship fixes via **1.2.8 (54)**; apply #297 migration to production before upload; archive/upload 54 after that; Garmin out of this round (`GARMIN_CONNECT_ENABLED` stays off; TEST-PASS section 6 deferred).

| Field | Value |
|---|---|
| Date | 2026-12-08 |
| Script | [docs/qa/phase4/TEST-PASS.md](./TEST-PASS.md) |
| App | `com.runsmart.lite` |
| Version / build under test | **1.2.8 (53)** |
| 53 release notes (as cut) | [docs/qa/releases/1.2.8/README.md](../releases/1.2.8/README.md) (superseded for the 54 cut; see history in git) |
| 53 bump commit | `ce3e81c` (release #298) |
| Method | Device only via USB + iPhone Mirroring. No Xcode install over TestFlight, no web-repo changes. |
| Operator | Agent drove mirroring where possible; founder handled unlock, trust, passwords. |

---

## Verdict

1. Do not treat build 53 as QA-complete. Only install preflight and one coach tab smoke (P4.1, personal-plan coach) were observed end to end.
2. Two known product bugs on 53 are fixed in **#300** (merged to `origin/main` as `aa8386b`): general Add sheet init, and blank coach name to "Your coach". Status on 53: **fixed in 300, re-test on 54**.
3. Remaining TEST-PASS rows are **Not run** or **Blocked**, not Pass.
4. Path forward (founder): release **1.2.8 (54)** from current main (includes #297 app code, #299, #300), apply #297 SQL to production before upload, then founder runs the device re-test. No agent phone driving on that pass.

---

## Environment

### Phones

| Role | Device | UDID (preflight) | Notes |
|---|---|---|---|
| Coach | iPhone 17 (Nadav.Yigal's iPhone) | `6382D802-928F-57D1-8079-853470B0EF59` | Primary coach checks |
| Athlete | iPhone 13 | `4A1D6EF2-8945-55B8-931A-46980B2A27E2` | Athlete script largely not run |
| Excluded | iPhone (77) | | Never targeted |

### Installed build (read-only `devicectl device info apps`)

| Phone | Bundle | Marketing version | Build |
|---|---|---|---|
| Coach iPhone 17 | `com.runsmart.lite` | 1.2.8 | 53 |
| Athlete iPhone 13 | `com.runsmart.lite` | 1.2.8 | 53 |

### What 53 included when cut (#298)

- Phase 4: P4.1 to P4.6 (#287, #288, #289, #290, #292, #294)
- HealthKit background import (#293)
- Also on main by then: Garmin HTTPS callback (#266), PRODUCT.md (#274), test script (#295), phase 5 plan (#296)

**Not in the 53 binary:** #297 RPC app path as later merged, #299 draft-race fix, #300 Add/blank-name fix. Concurrent Add on 53 used the pre-#297 client fallback. #297/#299/#300 are on `origin/main` for the 54 cut.

---

## Evidence provenance

| Claim | Who saw it | How |
|---|---|---|
| 1.2.8 (53) installed on both phones | Agent | `devicectl` JSON (`bundleVersion` 53, `version` 1.2.8) |
| Coach P4.1 tabs / Today groupings | Agent | iPhone Mirroring on coach iPhone 17 |
| Athlete Today glance | Agent | Incidental mirror view only; not a completed athlete checklist |
| Add sheet / blank coach bugs on 53 | Founder + #300 | Founder stated known; fixed in #300 with tests |
| Most other checklist rows | | **Not run** |

---

## Full checklist vs script

Legend: **Pass** / **Fail** / **Blocked** / **Not run** / **fixed in 300, re-test on 54** / **deferred (54)**

### 1. TestFlight smoke

| Step | Result | Observed |
|---|---|---|
| Both phones on build; launch without crash | **Pass** (install) / **Partial** (launch) | Install verified on both. Coach app launched. Athlete launch + background/reopen script **Not run**. |
| Athlete + coach sessions; Run + Report; background | **Not run** (two-phone) | Coach Run + Report opened during P4.1 only. |

### 2. Athlete account

| Step | Result | Observed |
|---|---|---|
| Today + athlete tab bar | **Not run** | Incidental glance: Hebrew name, Coached by Nadav, Easy 6 km. Not marked Pass. |
| Plan detail; Profile + Connected | **Not run** | |
| Coached / uncoached no-plan Build copy | **Not run** | |

### 3. Coach account

| Step | Result | Observed |
|---|---|---|
| Coach Today groups + expand On track + personal run | **Partial Pass** | Needs you today (1) with pain + missed easy; On track (1) collapsed (expand **Not run**); Your run after athletes = Easy 5 km. |
| Plan My plan / Athletes; athlete stays open | **Partial** / **Not run** | My plan week 3/3 speed plan; Athletes · 2. Open athlete + segment switch **Not run**. |
| Athlete page; missed; short run; Edit/Move cancel | **Not run** | |
| Pain reply cancel | **Not run** | Pain flag seen on Today only. |
| Empty coach; offline; error + Try again | **Not run** | |
| Add: log a run | **fixed in 300, re-test on 54** | |
| Add: plan a workout + day-taken + athlete For= | **fixed in 300, re-test on 54** | |
| Add: concurrent same-day saves | **Not run** | Re-test on 54 after #297 production apply. |
| Profile plan setup (fresh coach) | **Not run** | Populated coach: Individual Plans; Garmin + HealthKit Disconnected. |

### 4. Coach push routing

| Step | Result |
|---|---|
| Athlete run notification to coach | **Not run** |
| Athlete reply notification to coach | **Not run** |

### 5. HealthKit background import

| Step | Result |
|---|---|
| Signed in / signed out / disconnect | **Not run** |

### 6. Garmin connect / sync / disconnect

| Step | Result |
|---|---|
| All Garmin rows | **deferred (54)** | Founder: out of this round. Flag stays off. |

---

## Failure list (single list)

| # | Step | What happened | Evidence | Severity |
|---|---|---|---|---|
| F1 | General Add sheet | Broken on 53 (sheet model not initialized). Fixed in #300. | #300 / `0523a14` | High → **fixed in 300, re-test on 54** |
| F2 | Blank coach name | Empty label instead of "Your coach". Fixed in #300. | #300 / `0523a14` | Medium → **fixed in 300, re-test on 54** |
| F3 | Pass continuity | Mirroring locked or buried; phone often not on RunSmart. | Session notes | Process |
| F4 | `gh` auth | Keyring token invalid; blocks agent PR push until founder re-auths. | `gh auth status` | Process |

No additional device Fail rows with screenshot paths. Day detail, pain, empty/offline, notifications, HealthKit, and concurrent saves were **Not run**.

---

## Detailed observation: P4.1 coach with personal plan (Pass)

**Phone:** iPhone 17 · **Build:** 1.2.8 (53) · **Role:** coach with personal plan

| Tab | Observation |
|---|---|
| Today | Needs you today (1) with pain flag and missed easy run; On track (1) collapsed; Your run · after your athletes = Easy 5 km |
| Plan | My plan and Athletes · 2; 3-week speed plan, week 3 of 3 |
| Run | Free Run; Start Run; GPS ready to request |
| Report | Last 14 days 0.0 km, 0 runs |
| Profile | Same session; Individual Plans; Garmin Disconnected; HealthKit Disconnected |

No separate Coach tab. Session stayed signed in across those taps.

---

## Re-test list for 1.2.8 (54)

See also [BUILD-54-FIXTURES.md](./BUILD-54-FIXTURES.md).

1. **General Add (coach):** My plan Add log past run once; plan workout on free day; day-taken keeps original; athlete page + Add For= athlete; Log a run only after For= Me.
2. **General Add (athlete):** both modes; draft while editing; one past run; one future workout on the intended day.
3. **Blank coach name:** Today, Plan, plan setup show **Your coach**.
4. **Collateral:** correct For= on athlete + Add; coached no-plan card names coach when present; five-tab smoke; Add present/dismiss no crash.
5. **Script debt from incomplete 53 (still required before calling the phase done):** expand On track; Plan athlete persistence; missed / short-run day detail; pain reply cancel; empty coach; offline; error retry; concurrent two-phone same-day save (with #297 applied); push routing; HealthKit signed-in / out / disconnect with background evidence rules.
6. **Garmin:** deferred. Do not run section 6.

---

## Explicitly NOT done on 53

- Full TEST-PASS execution
- Archive / TestFlight upload of 54 (separate founder-approved step)
- Production migration apply (separate step)
- Web repo changes
- Agent typing passwords or 2FA

---

*End of corrected 53 report. Not a release approval for 53 or 54.*
