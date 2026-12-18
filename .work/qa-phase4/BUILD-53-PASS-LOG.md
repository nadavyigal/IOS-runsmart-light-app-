# Phase 4 TEST-PASS — build 1.2.8 (53)

**Full handoff report:** [docs/qa/phase4/BUILD-53-QA-REPORT.md](../../docs/qa/phase4/BUILD-53-QA-REPORT.md)

Started: 2026-12-08 (continued from prior session)
Source commit for TestFlight: aa8386b1f5fe84b5ff08492922ed299589c73e41
Phones: coach = iPhone 17; athlete = iPhone 13; never iPhone (77)

## Known (do not re-fail on 53)

| Step | Status | Note |
|---|---|---|
| General Add sheet (coach Plan > Add, athlete Plan > Add) | fixed in 300, re-test on 54 | `0523a14` on `fix/phase4-add-sheet-coach-name` — sheet model init on presentation |
| Blank coach name → "Your coach" (Today, Plan, plan setup card) | fixed in 300, re-test on 54 | same commit; CoachDisplayName / presence fallback |

## Results

| Check | Role | Result | Evidence | Notes |
|---|---|---|---|---|
| Smoke: 1.2.8 (53) installed | both | Pass (prior) | devicectl apps | Verified installed, not launched by that check |
| P4.1 coach tabs with personal plan | coach | Pass (prior) | agent drove mirror | Today / Plan / Run / Report / Profile; no separate Coach tab |
| Expand On track | coach | — | | |
| Plan My plan / Athletes; athlete stays open | coach | — | | |
| Athlete day: missed + short run + Edit/Move cancel | coach | — | | |
| Pain reply cancel | coach | — | | |
| Empty coach + offline/error | coach | — | | |
| Add: log a run | coach | fixed in 300, re-test on 54 | | Skip deep fail on 53 |
| Add: plan a workout + day-taken | coach | fixed in 300, re-test on 54 | | Skip deep fail on 53 |
| Add: athlete + Add For=athlete | coach | fixed in 300, re-test on 54 | | Skip deep fail on 53 |
| Add: concurrent same-day saves | linked | — | | #297 migration status: check current fallback |
| Profile plan setup | coach | — | | |
| Athlete Today/Plan/Profile + session | athlete | — | | mirror currently on athlete Today (מתאמן של נדב / Coached by Nadav) |
| Coached / uncoached no-plan | athlete | — | | |
| Athlete Add flows | athlete | fixed in 300, re-test on 54 | | |
| Blank coach name fixture | athlete | fixed in 300, re-test on 54 | | |
| Push run + reply routing | coach | — | | |
| HealthKit signed-in / out / disconnect | athlete | — | | |
| Garmin connect/sync/disconnect | athlete | — | | Block if flag/account unavailable |

## Failure list (one list for the whole pass)

| Step | What happened | Screenshot | Severity |
|---|---|---|---|
| (none new yet beyond known 300 items) | | | |

## Blockers now

- iPhone Mirroring window not on desktop (clicks hit Cursor). Need founder to open/unlock mirror on the **coach iPhone 17**.
- `gh` auth token invalid in keyring — needed before fix PRs / release PR.
