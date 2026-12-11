# CoachRunner 1.3.1 (57)

Source: `origin/main` `b19be53` (merge of #322). 1.3.0 (56) is approved and live (founder, 2026-12-11); the 1.3.0 code is tagged `v1.3.0-56`.

## Version and build

- `MARKETING_VERSION` 1.3.1, `CURRENT_PROJECT_VERSION` 57 in all six configurations (#322).

## Included since 1.3.0 (56)

- C8.6 AI plan draft (#314, M7 applied), C8.12 club messages (#313, M9 applied), C8.11 one workout for several athletes (#317), C8.7 review, edit and publish (#318, applied as prod 20261210163211), rebrand leftovers (#320).
- Edge functions `coach_notify`, `coach_message`, `push_selftest` deployed by the founder from `43424e4` on 2026-12-10.

## Validation (2026-12-11)

- CI on #322: iOS build and unit tests passed (29m).
- Archive: `~/Library/Developer/Xcode/Archives/2026-12-11/CoachRunner-1.3.1-57.xcarchive`. App `com.runsmart.lite` 1.3.1 (57) "CoachRunner"; extension `com.runsmart.lite.runliveactivity` 1.3.1 (57) "Run from CoachRunner". PostHog key non-empty. `codesign --verify --deep --strict` ok. Both dSYMs present.
- `scripts/verify-release-backend.py` on the archived app: passed ([build57-archive-backend.json](build57-archive-backend.json)).
- Signed IPA exported with `ExportOptionsAppStore.plist`: `~/Library/Developer/Xcode/Archives/2026-12-11/CoachRunner-1.3.1-57.ipa` (16 MB). Apple Distribution (8VC4R5M425), `codesign --verify --deep --strict` ok, `aps-environment` production, `get-task-allow` false.

## Upload (founder step)

Xcode > Window > Organizer > Archives > CoachRunner-1.3.1-57 > Distribute App > App Store Connect > Upload. Or drag the IPA into Transporter.

## Not covered

- No signed-in coach or athlete run-through on a device yet. Run the real-device QA checklist on TestFlight before Submit for Review.
- `coach_v2_ai` production value not checked; it decides whether the AI draft line stays in What's New.
