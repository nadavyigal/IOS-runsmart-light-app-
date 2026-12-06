# Codex review fixes, #278 and #279 (2026-12-04)

Rendered on the iPhone 17 Pro simulator (iOS 26.5) by `RedesignCodexFixesScreenshotTests`,
at the default text size and at AX5. Regenerate:

    TEST_RUNNER_CODEX_FIX_SHOTS="$PWD/docs/qa/redesign-step2/codex-fixes" xcodebuild test \
      -project "IOS RunSmart app.xcodeproj" -scheme "IOS RunSmart app" \
      -destination "platform=iOS Simulator,name=iPhone 17 Pro" \
      -only-testing:"IOS RunSmart appTests/RedesignCodexFixesScreenshotTests"

| File | Shows |
|------|-------|
| 01-sign-in-loading-* | Night spinner on the pale disabled fill |
| 02-route-card-benchmark-* | Cream text on a berry chip over the dark scrim |
| 03-share-card-* | Share sheet dark again around the dark poster |
| 04-tab-bar-* | Tab labels scale, capped at accessibility1 |
| 05-week-strip-two-workouts-* | "2" badge on a day with two workouts; VoiceOver text names both |
| 06-workout-detail-* | Description, "Why" and steps scale; steps stack at AX sizes |

The week strip menu (tap a day with two workouts) is not in a still image. Hand test it.
