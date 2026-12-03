# CoachRunner redesign rollout (RunSmart iOS)

Date: 2026-12-03. Status: step 0 (freeze) in review.
Shared branch: `redesign/coachrunner-v1`, cut from `origin/main` at `468da58`.
Tokens: `DESIGN.md` at the repo root.
Source: canvas artifact `642a4066-b500-4938-95d2-4c61d202e74a`, version `1796323518-7ef2`
(69 boards).

## Founder decisions (2026-12-03)

- The app stays RunSmart until legal clears CoachRunner. No change to
  `RunSmartBrand.appName`, icon, App Store text, bundle id, Supabase or domains. No new
  "RunSmart" literals.
- Light theme only (cream and berry). No dark variant now.
- The AI is called "AI Coach".

## Branch rules

- Steps 1 to 3 are PRs into `redesign/coachrunner-v1`, never into `main`.
- Rebase `redesign/coachrunner-v1` on `main` once a week (coach PRs #273, #275, #276,
  #272, Garmin #266 and HealthKit #268 keep landing there).
- `redesign/coachrunner-v1` merges into `main` once, after an internal TestFlight build
  passes, with the founder's explicit yes.
- No new dependencies. No migrations, App Store uploads or production changes.
- One step at a time: implement, verify, report, then wait for the founder's OK.

## Gates for every step (1 to 5)

1. Xcode build passes (`xcodebuild build`, scheme `IOS RunSmart app`).
2. Unit tests pass on the iOS 26.3 and 26.5 iPhone 17 simulators (see
   `tasks/lessons.md` 2026-10-05).
3. Simulator screenshots of each touched screen, placed next to its board.
4. Hand test on both iPhones by the founder.
5. Fresh DerivedData if the work came from another agent (lessons 2026-11-17).

## The 6 steps

### Step 0: freeze (this PR, docs only)
`DESIGN.md`, this plan, `tasks/progress.md`. Base branch pushed.

### Step 1: foundation
Files: `DesignSystem/RunSmartDesignSystem.swift`, `DesignSystem/RunSmartTypography.swift`,
`DesignSystem/RunSmartBrand.swift` (values only), the files below.
1. Palette swap: change token values in place per `DESIGN.md` section 1. Add the new
   tokens. Names stay, so about 1,600 call sites move with no edits.
2. Remove the dark locks. 22 `.preferredColorScheme(.dark)` calls on `origin/main`:
   - 11 in live code: `App/RunSmartLiteAppShell.swift:318`, `Features/Auth/SignInView.swift:285`,
     `Features/Auth/EmailSignInView.swift:34`, `Features/Activity/ShareRunView.swift:115`,
     `Features/Strava/StravaConnectionView.swift:51`, `Features/Coach/CoachFlowView.swift:26`,
     `Features/V2/CoachLockViews.swift:70`, `Features/Run/PostRunSummaryView.swift:149,154`,
     `Features/Secondary/SecondaryFlowView.swift:226,1290`.
   - 11 in `#Preview` blocks: `AdaptiveCoachCard`, `FlexWeekFlowView`,
     `GentleCoachInterventionCard`, `FlexWeekReasonPicker` (2), `FlexWeekDiffView`,
     `FlexWeekEntryView`, `BenchmarkComparisonCard`, `RouteDetailView`,
     `FullBleedRouteCard`, `SaveRouteSheet`.
   - Replace with `.preferredColorScheme(.light)` at the app shell so a phone in dark mode
     still gets the light app, and set `UIUserInterfaceStyle = Light` in `RunSmartInfo.plist`.
3. Fix hardcoded colors. Today: 112 `Color.white` / `Color.black` uses in 37 files, plus
   91 `.white` / `.black` shorthands. (The brief said about 137; this is the measured count.)
   White text on dark fills becomes `textPrimary` or stays white only on berry fills.
   Black on lime becomes white on berry.
4. Type: values per `DESIGN.md` section 2; turn the tracking helpers back on.
5. New tab bar per `DESIGN.md` section 5: floating white bar, five equal tabs, line icons,
   no raised Run button.
6. Components: cards, buttons, chips, section label, segmented picker, background.
Exceptions kept dark for now: share posters and route images (`Features/Sharing/*`).
Expected scope: the 3 design-system files plus up to about 40 screen files for the
white/black fixes. That is planned scope, not a scope-gate breach.

### Step 2: core screens restyle
Today, Plan, Workout, Run, Report, Profile, auth, onboarding. Layout changes to match the
boards (hero card, week strip, nudge row, stat tiles, workout detail).
Starts only after the founder says the core boards are final.

### Step 3: coach screens restyle
Coach Today, athlete page, athlete day, editor, chip menu, Plan with My plan and Athletes.
Starts only after PRs #273, #275 and #276 are merged to `main` and rebased into the
shared branch.

### Step 4: new features
Each NEW-FEATURE board below becomes its own feature-planning story (spec, plan, data,
tests), on its own branch. None of them is part of steps 1 to 3.

### Step 5: rename
Only after legal clears CoachRunner: `RunSmartBrand.appName`, icon, the new mark
(`RunSmartLogoMark`, `RunSmartIconMark`), App Store text, `primaryLime` alias. Bundle id,
Supabase and domains need their own decision.

## Board map (69 boards)

Tags: **REF** = drawing of today's app, no work. **LOOK-ONLY** = restyle of a screen that
exists. **NEW-FEATURE** = behavior the app does not have yet (step 4). **BRAND** = step 5.
Paths are under `IOS RunSmart app/`.

### Row 1 to 3: Today, Plan, Workout

| Board | Swift file | Tag | Step |
|---|---|---|---|
| NowToday | `Features/Today/TodayTabView.swift` | REF | |
| TodayAthlete (no coach) | `Features/Today/TodayTabView.swift`, `WeeklyProgressCard.swift`, `GentleCoachInterventionCard` | LOOK-ONLY | 2 |
| TodayCoach (with Dana) | `TodayTabView.swift`, `Features/CoachMode/AthleteFeedbackViews.swift`, `CoachPresenceViews.swift` | LOOK-ONLY | 2 |
| NowPlan | `Features/Plan/PlanTabView.swift` | REF | |
| PlanAthlete (no coach) | `Features/Plan/PlanTabView.swift`, `FlexWeekEntryView.swift` | LOOK-ONLY | 2 |
| PlanCoach (with Dana) | `PlanTabView.swift`, `Features/V2/CoachLockViews.swift` | LOOK-ONLY ("Moved by you" label is new copy, check in step 2) | 2 |
| NowWorkout | `Features/Secondary/SecondaryFlowView.swift` (`WorkoutDetailScaffold`) | REF | |
| WorkoutAthlete (no coach) | `SecondaryFlowView.swift` (`WorkoutDetailScaffold`) | LOOK-ONLY | 2 |
| WorkoutCoach (C8.15) | `SecondaryFlowView.swift`, `Features/V2/CoachLockViews.swift` | LOOK-ONLY after #276 | 3 |
| AthleteConfirm (C8.15) | `Features/V2/CoachLockViews.swift` | LOOK-ONLY after #276 | 3 |

### Row 4: Coach

| Board | Swift file | Tag | Step |
|---|---|---|---|
| NowCoach | `Features/CoachMode/CoachTodayView.swift` | REF | |
| CoachToday (pins 1-4) | `Features/CoachMode/CoachTodayView.swift` | LOOK-ONLY | 3 |
| Main, athlete page (pins 5-7) | `Features/CoachMode/CoachAthleteDetail.swift` | LOOK-ONLY | 3 |
| CoachDay (pins 8-10) | `CoachAthleteDetail.swift` (`CoachDayDetailView`) | LOOK-ONLY | 3 |
| Editor (C8.2) | coach workout editor from PR #273 | LOOK-ONLY after #273 | 3 |
| ChipMenu (C8.4) | coach edit/move/delete from PR #275 | LOOK-ONLY after #275; "Swap as draft" depends on drafts | 3 |

### Row 5: Coach who runs their own plan

| Board | Swift file | Tag | Step |
|---|---|---|---|
| CoachTodayOwn | `Features/CoachMode/CoachTodayView.swift` | NEW-FEATURE (coach's own run on Coach Today) | 4 |
| CoachPlanMine | `Features/Plan/PlanTabView.swift` | NEW-FEATURE (coach gets the 5 athlete tabs, My plan segment) | 4 |
| CoachPlanAthletes | new (athlete list inside Plan; today in `CoachAthleteList.swift`) | NEW-FEATURE | 4 |

### Row 6: One Add sheet

| Board | Swift file | Tag | Step |
|---|---|---|---|
| AddNow | `SecondaryFlowView.swift` (`AddActivityScaffold`), coach add from #273 | REF | |
| AddLog (athlete) | `AddActivityScaffold` | NEW-FEATURE (one sheet, one type list) | 4 |
| AddPlan (athlete) | new | NEW-FEATURE | 4 |
| AddCoach (for Yoni) | new, replaces #273 sheet | NEW-FEATURE | 4 |

### Row 7: Gaps

| Board | Swift file | Tag | Step |
|---|---|---|---|
| GapClubList, GapClubPage, GapClubMember, GapClubProfile, GapPublishSheet | new (`GroupPlanSettingsView.swift` is the closest today) | NEW-FEATURE (clubs) | 4 |
| GapEasePick, GapEasePreview | `Features/Plan/FlexWeek*` is the closest | NEW-FEATURE (Ease this week in the editor) | 4 |
| GapReply | `AthleteFeedbackViews.swift` (`FeedbackReplyThread`) | NEW-FEATURE (reply from pain card) | 4 |
| GapHebrewList, GapHebrewAthlete | `CoachAthleteList.swift`, `CoachAthleteDetail.swift` | NEW-FEATURE (Hebrew names, bidi) | 4 |
| GapEmptyAthlete | `TodayTabView.swift` | LOOK-ONLY (empty state) | 2 |
| GapEmptyCoach | `CoachTodayView.swift` | LOOK-ONLY (empty state) | 3 |
| GapEmptyCoached | `TodayTabView.swift`, `PlanTabView.swift` | LOOK-ONLY (empty state) | 3 |

### Row 8: Brand

| Board | Swift file | Tag | Step |
|---|---|---|---|
| BrandIcon, BrandIconCheck | `Assets.xcassets/AppIcon` | BRAND | 5 |
| BrandSymbol | `DesignSystem/RunSmartDesignSystem.swift` (colors now, mark later) | colors in step 1, mark BRAND | 1, 5 |
| BrandWordLight, BrandWordDark | `DesignSystem/RunSmartBrand.swift` (`RunSmartWordmark`) | BRAND | 5 |

### Row 9: Audit, coach flows

| Board | Swift file | Tag | Step |
|---|---|---|---|
| AuReview (Review changes, Publish) | new | NEW-FEATURE (drafts and publish) | 4 |
| AuCoachToday (grouped) | `CoachTodayView.swift` | NEW-FEATURE (groups, "new since last visit") | 4 |
| AuInvite | `Features/CoachMode/JoinCoachView.swift` | NEW-FEATURE (invite expiry) | 4 |
| AuConsent | `CoachPresenceViews.swift` (`CoachConsentNoticeSheet`) | LOOK-ONLY | 3 |
| AuConflict (already have a coach) | `JoinCoachView.swift` | NEW-FEATURE | 4 |
| AuLeaveAthlete | `MyCoachView.swift` (`LeaveCoachSheet`) | LOOK-ONLY | 3 |
| AuRemoveCoach | `CoachAthleteDetail.swift` (`RemoveAthleteSheet`) | LOOK-ONLY | 3 |
| AuEndedAthlete, AuEndedCoach | new | NEW-FEATURE (access ended screens) | 4 |
| AuPostRun | `Features/Run/PostRunSummaryView.swift`, `RPESelector.swift`, `RunFlagViews.swift` | LOOK-ONLY | 2 |
| AuReceipt, AuReceiptLater | `PostRunSummaryView.swift` | NEW-FEATURE (review receipt, 72 h) | 4 |
| AuAthleteReply | `AthleteFeedbackViews.swift` | LOOK-ONLY | 3 |
| AuSkipConfirm | `Features/V2/CoachLockViews.swift` | LOOK-ONLY after #276 | 3 |
| AuChangedBy | `CoachAthleteDetail.swift` | NEW-FEATURE ("Changed by Yoni") | 4 |

### Row 10: Audit, builder and AI draft

| Board | Swift file | Tag | Step |
|---|---|---|---|
| AuBuildSteps, AuBuildAthletes, AuBuildCalendar | new | NEW-FEATURE (workout builder) | 4 |
| AuAIAsk, AuAIDraft | new | NEW-FEATURE (AI Coach drafts for coaches) | 4 |
| AuPubSuccess, AuPubFailed, AuPubConflict | new | NEW-FEATURE (publish outcomes) | 4 |

### Row 11: States and RTL

| Board | Swift file | Tag | Step |
|---|---|---|---|
| AuStatesAthleteToday | `TodayTabView.swift` | LOOK-ONLY (loading, empty, error, offline, partial) | 2 |
| AuStatesPlan | `PlanTabView.swift` | LOOK-ONLY for loading/error; draft bar is NEW-FEATURE | 2, 4 |
| AuStatesCoachToday | `CoachTodayView.swift` | LOOK-ONLY | 3 |
| AuStatesThread | `AthleteFeedbackViews.swift` | LOOK-ONLY | 3 |
| AuRTLToday | all of step 2 | NEW-FEATURE (Hebrew, right to left, large text) | 4 |

Count: 5 REF, 5 BRAND, 25 LOOK-ONLY (9 in step 2, 16 in step 3), 34 NEW-FEATURE.
Total 69.
Coach LOOK-ONLY rows that say "after #27x" are re-checked against `main` when step 3 starts.

## Open questions for the founder

1. Font: boards use SF Pro (`.default`); the brief says rounded. Recommendation:
   `.default` for text, `.rounded` for the big display number only.
2. Destructive button style is not drawn. Recommendation: white button, `#C0262D` text.
3. Share posters stay dark in step 1, or move to cream?
