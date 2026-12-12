# C8.6 AI draft plan — screenshots

Default Dynamic Type and AX5 (`.accessibility5`) renders for D1 setup, D2 progress/outcomes, the ready banner, and the read-only draft strip.

## Regenerate

```bash
TEST_RUNNER_COACH_PLAN_DRAFT_SHOTS="$PWD/docs/qa/phase5/c8.6" \
  xcodebuild test -scheme "IOS RunSmart app" \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=latest' \
  -only-testing:"IOS RunSmart appTests/CoachPlanDraftScreenshotTests" \
  -parallel-testing-enabled NO
```

The test process reads `COACH_PLAN_DRAFT_SHOTS` (xcodebuild strips the `TEST_RUNNER_` prefix).

## Files

| Prefix | Surface |
|---|---|
| `1-setup-*` | D1 prefilled (AX5 is paged `-1`/`-2`) |
| `2-sixteen-week-cap-*` | 16-week inline error |
| `3-marathon-too-soon-*` | per-distance minimum |
| `4-cap-reached-*` | daily AI cap |
| `5-paused-*` | `coach_v2_ai=false` |
| `6-offline-*` | Draft plan disabled |
| `7-open-draft-*` | Open it / Start over |
| `8`–`14` | Entry + D2 progress / failures / ready |
| `15-banner-*` | In-app draft-ready banner |
| `16-draft-readonly-*` | Draft strip + week list |

Tall AX5 shots are paged at 2000 pt (see `tasks/lessons.md`). Migration M7 (`20261209110000_coach_plan_versions.sql`) is written, not applied.
