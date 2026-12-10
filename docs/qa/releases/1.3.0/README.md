# CoachRunner 1.3.0 (56): first build under the new name

Source: branch `release/1.3.0-56`, from `origin/main` `f1a81bf` (merge of #316).

Why 1.3.0: Apple Legal notice APP289953 (2026-12-08) requires the RunSmart name to go. The founder approved CoachRunner. The rename shipped in #311 (display name, CR icon, launch mark, Live Activity name "Run from CoachRunner"). Bundle ID `com.runsmart.lite`, the `runsmart://` scheme and the runsmart-ai.com URLs stay unchanged.

## Version and build

- `MARKETING_VERSION` 1.2.8 to **1.3.0**; `CURRENT_PROJECT_VERSION` 54 to **56** in all six configurations (app, tests, Live Activity extension; Debug and Release).
- Build 55 lives on `release/1.2.8-55` (PR #307), so this cut skips to 56.
- 1.2.6 (46) is the App Store version.

## Included since the App Store version (1.2.6)

- Phase 4 coach follow-ups shipped to TestFlight in 1.2.8 (53 to 55): coach tabs, coach Today, athlete page, Add sheet, athlete adds own workout (#297), duplicate-save fix (#306).
- Phase 5: C8.3 structured steps and repeats (#309), C8.9 four-week calendar (#308), C8.10 templates (#312, M8 applied), C8.14 clubs and Plan Mode (#310, M11 applied).
- CoachRunner rename (#311).

## Validation (2026-12-10)

- Full unit suite, iPhone 17 Pro sim, iOS 26.5: 1856 tests, 1808 pass, 0 fail, 48 skipped (screenshot writers that skip without an output folder).
- Coach screenshots rendered by `CoachCalendarScreenshotTests`, `CoachTemplatesScreenshotTests`, `CoachClubScreenshotTests`, `CoachWorkoutStepsScreenshotTests`: all pass; calendar, templates list, club page checked by eye.
- iPhone SE (3rd gen) sim smoke, Debug build in demo mode: welcome screen says CoachRunner, CR launch mark, Today and Plan render, home screen icon is the CR mark labelled "CoachRunner". Coach Mode is off in demo mode, so coach screens were covered by the screenshot tests above, not by a signed-in coach.
- Archive: `~/Library/Developer/Xcode/Archives/2026-12-10/CoachRunner-1.3.0-56.xcarchive`. App `com.runsmart.lite` 1.3.0 (56) "CoachRunner"; extension `com.runsmart.lite.runliveactivity` 1.3.0 (56) "Run from CoachRunner". PostHog key non-empty. `codesign --verify --deep --strict` ok. Both dSYMs present.
- `scripts/verify-release-backend.py` on the archived app: passed ([build56-archive-backend.json](build56-archive-backend.json)).

## Upload (2026-12-10)

- `xcodebuild -exportArchive` with `ExportOptionsAppStoreUpload.plist` failed: "Failed to find an account with App Store Connect access for team 8VC4R5M425". Xcode's account sign-in has lapsed since build 55 uploaded on 2026-12-09.
- Signed IPA exported instead with `ExportOptionsAppStore.plist`: `~/Library/Developer/Xcode/Archives/2026-12-10/CoachRunner-1.3.0-56.ipa`. Apple Distribution (8VC4R5M425), `codesign --verify --deep --strict` ok, `aps-environment` production, `get-task-allow` false.
- Founder step: Xcode > Window > Organizer > Archives > CoachRunner-1.3.0-56 > Distribute App > App Store Connect > Upload (sign in again when asked).

## Not covered

- No signed-in coach run-through on a simulator or device for this build. Do one TestFlight pass as a coach (calendar, a template, a club) before Submit for Review.
