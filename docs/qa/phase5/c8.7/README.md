# C8.7 Review / Edit / Publish — screenshots

Default Dynamic Type and AX5 (`.accessibility5`) renders for D3 draft review, D4 publish summary, and D5 versions.

## Regenerate

```bash
TEST_RUNNER_COACH_PLAN_REVIEW_SHOTS="$PWD/docs/qa/phase5/c8.7" \
  xcodebuild test -scheme "IOS RunSmart app" \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=latest' \
  -only-testing:"IOS RunSmart appTests/CoachPlanReviewScreenshotTests" \
  -parallel-testing-enabled NO
```

The test process reads `COACH_PLAN_REVIEW_SHOTS` (xcodebuild strips the `TEST_RUNNER_` prefix).

## Files

| Prefix | Surface |
|---|---|
| `1-review-*` | D3 strip + week cards + Your change |
| `2-review-offline-*` | Offline read-only notice |
| `3-publish-summary-*` | D4 summary + next-7-days diff |
| `4-publish-stale-*` | Stale revision copy |
| `5-publish-link-gone-*` | Link-gone copy |
| `6-versions-*` | D5 versions list |

Migration `20261209160000_coach_plan_review_publish.sql` is written, not applied.
