# Redesign step 3: coach screens QA (2026-12-04)

iPhone 17 simulator, iOS 26.5, light theme. Every screen at the default text size and at AX5
(accessibility-extra-extra-extra-large). Long AX5 pages are split into `-part1`, `-part2`.

Coach and C8 screens are rendered by `RedesignStep3ScreenshotTests` with mock data. Regenerate:

    TEST_RUNNER_STEP3_SHOTS="$PWD/docs/qa/redesign-step3" xcodebuild test \
      -project "IOS RunSmart app.xcodeproj" -scheme "IOS RunSmart app" \
      -destination "platform=iOS Simulator,name=iPhone 17" \
      -only-testing:"IOS RunSmart appTests/RedesignStep3ScreenshotTests"

Athlete tabs are simulator screenshots of the demo app
(`-RUNSMART_DEMO_MODE -INITIAL_TAB <Today|Plan|Run|Report|Profile>`, AX5 set with
`xcrun simctl ui <id> content_size`).

## Coach screens

| File | Screen | Board |
|------|--------|-------|
| coach-01-today-* | Coach tab: name card plus Today triage list (pain, news) | CoachToday |
| coach-02-plan-mode-* | Plan Mode picker on the Coach tab | AuCoachToday |
| coach-03-athlete-detail-* | Athlete page: week strip, Add workout, week note | Main |
| coach-04-day-detail-* | Day detail with Edit, Move to…, Delete | CoachDay, ChipMenu |
| coach-05-editor-new-* | C8.2 editor, new workout, direct Save | Editor |
| coach-06-editor-conflict-* | Editor with the "changed on another phone" banner | Editor |
| coach-07-move-sheet-* | B5 day picker | ChipMenu |
| coach-08-toasts-sync-tags-* | Undo toasts, "Waiting to sync" and link-ended rows, lock tag, "Updated" pill | AthleteConfirm |
| coach-09-editor-link-ended-* | Editor link-ended banner | Editor |
| coach-12-remove-athlete-* | Remove athlete sheet | AuRemoveCoach |

## Athlete screens

| File | Screen | Board |
|------|--------|-------|
| athlete-tab-today-* | Today | TodayAthlete |
| athlete-tab-plan-* | Plan | PlanAthlete |
| athlete-tab-run-* | Run (demo shows its "Unfinished run found" prompt) | |
| athlete-tab-report-* | Report | AuPostRun |
| athlete-tab-profile-* | Profile | |
| athlete-workout-detail-coach-set-* | Workout detail on a coach-set workout | WorkoutCoach |
| athlete-c815-actions-* | C8.15 Skip / Move, caption, undo toast | WorkoutCoach |
| athlete-c815-confirm-* | C8.15 confirm card | AthleteConfirm, AuSkipConfirm |
| athlete-c815-day-picker-* | C8.15 day picker | AthleteConfirm |
| athlete-lock-views-* | Locked workout notice and the plan-locked block | |

## Known at AX5

- Long single words hyphenate at AX5 on a 390 pt screen ("No-vember", "Some-thing off"). Text is
  never clipped.
- Skip and Move on the workout detail need a live v2 coach link, so the workout detail shot shows
  the lock tag only; the actions are in `athlete-c815-actions-*`.

## Not covered

- Coach tab header and invite card: they need a signed-in coach account. Hand test on device.
- Hand test on both iPhones (Codex is out of credits).
