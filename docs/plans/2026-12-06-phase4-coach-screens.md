# Phase 4: coach screens for a coach who also runs (P4.1 to P4.6)

Date: 2026-12-06. Status: DRAFT for founder approval. No code until approved.
Source: the canvas "CoachRunner coach screens, end state" (rows 4 to 7 and 11) and
`docs/plans/2026-12-03-coachrunner-redesign-rollout.md`, step 4, rows 5 and 6.

## Goal

A coach opens the app and sees, in this order: the athletes who need them today, then their own run.
Today and Plan replace the separate Coach tab. An athlete without a human coach sees no change.

## Today's code (what we replace)

- `App/RunSmartLiteAppShell.swift:676-691`: coaches get an extra `.coach` tab with `CoachTabView`.
- `RunSmartTab.visibleTabs(isCoach:coachModeEnabled:)` builds the tab list.
- `Features/CoachMode/CoachTodayView.swift`, `CoachAthleteList.swift`, `CoachAthleteDetail.swift` hold the coach screens.

## Stories, in build order

| ID | Story | Boards | Main files | Data change |
|---|---|---|---|---|
| P4.1 | **Coach tabs.** A coach gets the athlete's 5 tabs (Today, Plan, Run, Report, Profile). The `.coach` tab goes away. A coach with no plan of their own sees "Athletes" in place of Plan. The plan-setup question moves to Profile. | CoachTodayOwn, NowCoach, pin 1 and 4 | `RunSmartLiteAppShell.swift`, `RunSmartTab`, `ProfileTabView.swift` | None |
| P4.2 | **Coach Today.** Athletes first, grouped: Needs you today, Check in, On track. Then the coach's own run card (same card an athlete sees). Each day has its letter and a line in words ("0 of 3, missed Tue"). Quiet sits inside the athlete card. | CoachToday, CoachTodayOwn, AuCoachToday, pins 2 and 3 | `CoachTodayView.swift`, `TodayTabView.swift` | None |
| P4.3 | **Plan: My plan and Athletes.** Two segments. My plan is the athlete Plan screen, unchanged. Athletes is the athlete list (today in `CoachAthleteList.swift`). No segment when the coach has no plan. | CoachPlanMine, CoachPlanAthletes | `PlanTabView.swift`, `CoachAthleteList.swift` | None |
| P4.4 | **Athlete page and day.** Every day names its workout; tap to edit or move; "+ Add" on rest days. The pain report sits on top with Reply (free text, no preset chips) and the doctor or physio line. The name shows once. One Planned card, Missed shown once, time first. A run under 60 s is marked Not counted. | CoachDay, Main, pins 5 to 10, GapReply | `CoachAthleteDetail.swift`, `AthleteFeedbackViews.swift` | None |
| P4.5 | **Empty and error states.** New coach with 0 athletes, athlete with no plan, joined a coach with no plan yet. Loading, error and offline for Coach Today (offline: coach can edit drafts; publish waits). | GapEmptyCoach, GapEmptyAthlete, GapEmptyCoached, AuStatesCoachToday | `CoachTodayView.swift`, `TodayTabView.swift`, `PlanTabView.swift` | None |
| P4.6 | **One Add sheet.** One sheet, two modes: Log a run (past date, saves to history) and Plan a workout (today or later). The coach gets a For picker (Me or an athlete); Log a run only for Me. Replaces the #273 coach add sheet. Types: Easy, Long, Tempo, Intervals, Hills, Recovery, Race, parkrun. | AddNow, AddLog, AddPlan, AddCoach | `SecondaryFlowView.swift` (`AddActivityScaffold`), the C8.2 add path | Check: athlete "Plan a workout" writes to the athlete's own plan. If the current tables can't hold it, stop and ask (migration). |

## Not in phase 4 (later phases, stories exist or need writing)

Workout builder (C8.9 calendar, C8.10 templates, C8.11 several athletes), AI drafts (C8.6),
Review changes and Publish (C8.7), clubs (C8.12, C8.14), Ease this week, full Hebrew RTL,
the 72 h receipt. The CoachRunner rename stays step 5, after legal.

## How each story ships

- One branch per story from `redesign/coachrunner-v1`, one PR into it.
- Gates: build, full unit suite (baseline 1644 passed, 0 failed), AX5 and default screenshot test for each new screen, simulator smoke test.
- Review: CodeRabbit (ask with `@coderabbitai review`, it skips non-main PRs on its own) or the `code-reviewer` agent. Never the author alone.
- One device pass on both phones after P4.6 (the last story), not per story.

## Risks

- P4.1 touches the app shell: a wrong tab list can hide Run or Profile for coaches. Unit test the tab list for 4 cases: athlete, coached athlete, coach with plan, coach without plan.
- P4.6 (Add sheet) may need a data change. It is last for that reason.
- Removing `.coach` breaks deep links that open the Coach tab. Map them to Today in P4.1.
