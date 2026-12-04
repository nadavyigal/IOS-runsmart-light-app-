# Redesign step 2: core athlete screens QA (2026-12-03)

Simulator: iPhone 17, iOS 26.5, demo mode. Light theme only.

| Screen | Board | Screenshot |
|---|---|---|
| Today | TodayAthlete | ![](today-athlete.png) |
| Plan | PlanAthlete | ![](plan-athlete.png) |
| Workout detail | WorkoutAthlete | ![](workout-athlete.png) |
| Report | AuPostRun (stat tiles) | ![](report.png) |
| Sign-in | Auth boards | ![](sign-in.png) |
| Onboarding | Onboarding boards | ![](onboarding.png) |
| Profile | no board, unchanged | ![](profile.png) |

## Dynamic Type (accessibility-extra-extra-extra-large)

- Today: ![](today-athlete-dynamic-type-ax5.png)
- Plan: ![](plan-athlete-dynamic-type-ax5.png)

No clipping. Most text does not grow, because the step 1 fonts are fixed `Font.system(size:)`. Only the chips grow. Fix belongs in the design system, not in step 2.

## Not covered by screenshots

- Coach-linked athlete (blue pins on Today and Plan): no demo switch, needs a hand test.
- Workout and Report at AX5: not captured.
