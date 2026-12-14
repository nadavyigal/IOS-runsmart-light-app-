# CoachRunner 1.3.1 (60)

The release source is `2656774187fc8245e634fa28c78ca45774917635`. The route benchmark fix `5c96738` is an ancestor. No deployment, migration, upload or submission is part of this candidate.

## Changes and regression coverage

| Fix | Source lines | Checks |
| --- | --- | --- |
| Server history | SupabaseRunSmartServices.swift 794-819, 919-948, 3137-3166 and RunSmartProductionServices.swift 36-38, 302-315, 341-344, 652-659 | RunHistoryAccountIsolationTests.swift 559-620 covers server-only runs, owner checks, local precedence, offline fallback, native and Health deletions and account changes. |
| Shares | RunSharePosterRenderer.swift 26, 278-284, 296-468, 487-495 | RunSharePosterRenderTests.swift 63-81 checks header text and bounds in all three layouts. The shared draw path includes the CR tile. Share captions and the extension display name already use CoachRunner. |
| Distance | TrainingPlanRepository.swift 1328, 1799, 1856-1869, PlanPresentationModels.swift 121-131, StructuredWorkoutFactory.swift 392-401 and 465-468, RouteSuggestionRanker.swift 216-223 | RunSmartReadinessTests.swift 388-407 checks 3, 3.5, 4, 4.5 and 10 km and comma-decimal totals, guide distance and pace. |
| Apple Health | HealthKitSyncService.swift 480-527 and 670-697, SupabaseRunSmartServices.swift 79-104 and 1390-1427, ProfileTabView.swift 13, 52-55 and 349, SecondaryFlowView.swift 2394-2395, 2436-2448, 2532-2534 and 2625 | RunSmartReadinessTests.swift 5402-5418 and RunHistoryAccountIsolationTests.swift 622-665 check type sets, write status and per-account intent. |

## What the app can verify

History reads the authenticated owner's last 365 days, up to 500 rows, under existing RLS. The cache contains summaries. It cannot restore missing GPS samples. Report, Profile and Today use the shared recent-run path. The 14-day list retains the existing minimum of 1 km and 8 minutes and pace range of 2:30 to 20:00 per km. Analytics uses 120 days.

The Health entitlement and usage text were already present. The connection row previously described import state. Apple's [authorization status](https://developer.apple.com/documentation/healthkit/hkauthorizationstatus) covers writes and keeps read choices private. The app already requests Workouts, workout routes, walking/running distance and active energy. A finished native run goes through the owner check, duplicate check, workout builder and optional route writer. The previous early return could bypass an undecided write request. The new gate respects an explicit disconnect and checks the live write state after the permission sheet. The original phone's choices and the reason Workouts was absent from its sheet cannot be established from source.

## Physical verification

Use the device script in the PR. Confirm the Health permission sheet on a fresh install and an upgrade, the denied-state instructions, navigation to Health and refresh after returning. Check the saved workout, optional samples, route and duplicate prevention on both phones. Verify the second phone sees the Dec 12 run only under its owner. Repeat the saved-report benchmark checks after relaunch. Do not claim verified Apple Health export in release notes before these checks.

## Simulator verification

On iPhone Air, iOS 26.5, the full unit target completed with 1,958 passed, 52 skipped and 0 failed out of 2,010. The result bundle includes XCTest and Swift Testing. The first pass needed a simulator location service restart. The final pass completed without intervention. The build 60 app and extension identifiers, versions and display names matched. Report.png and RunShare.png show demo data. The export examples use a synthetic route.

The simulator exported Story.png (1080 × 1920), Feed.png (1080 × 1350) and a ten-second video. Video.png is the decoded 9.0-second frame (1080 × 1920). All three show the CR tile and CoachRunner clear of the statistics. The release PR records signing, packaged backend verification and final review results.

The owner check also covers queued background deliveries. Legacy disconnects remain in force until a runner opts in. On an upgrade, verify disconnect survives relaunch and that switching users cannot import workouts for a disconnected account. The initial Health read still skips pre-anchor deletions. Check this on a fresh phone.
