# HealthKit background delivery: device checklist

Stage 2 (spec: web repo `specs/runsmart-workout-sync.md`, Phase 1b). The Simulator cannot run HealthKit background delivery, so these checks need a real iPhone (and an Apple Watch for step 3).

## Before you start

1. Developer portal: App ID `com.runsmart.lite` (team `8VC4R5M425`) → HealthKit → turn on **Background Delivery**. Regenerate the provisioning profile (Xcode automatic signing does this on the next build).
2. Install a build from this branch on the phone. Sign in.
3. Settings → Health connected (the in-app Connect flow). Open the app once with Health connected: this runs the first import and stores the anchor. Background wakes wait for that first import.
4. Keep PostHog open on the person for this device to see events.

## Checks

| # | Do | Expect |
|---|---|---|
| 1 | Open the app, then press Home (or swipe up) so it goes to the background. Do not swipe it away. | Nothing changes yet. |
| 2 | In the Health app (iPhone), add a running workout by hand for today. Lock the phone. Wait 5-15 minutes. | PostHog: `healthkit_bg_wake` with `initial = false` (every launch also sends one with `initial = true`), then `healthkit_workout_imported` with `source_app = other` (a workout typed into Health comes from `com.apple.Health`) and `trigger = background`, then `healthkit_bg_fetch_result` with `imported_count = 1`. The run is in Supabase `runs` without opening the app. |
| 3 | Record a short outdoor run on an Apple Watch with Apple's Workout app. Keep the phone locked. | Same events, `source_app = apple_watch`. Route and average heart rate are on the run when you open the app. |
| 4 | If you use Garmin Connect with "Apple Health" sharing on: finish a Garmin run, let Garmin Connect sync. | `source_app = garmin_connect`. **The app still shows "Apple Health"** as the source, never "Garmin" (2026-06-22 attribution rule). |
| 5 | Delete the workout from step 2 in the Health app. Wait, or open the app and pull Sync. | The run disappears from the app's list. It stays in Supabase (Phase 1 hides locally only). If a background wake picked up the delete, `healthkit_bg_fetch_result` shows `deleted_count = 1`. If Sync picked it up, there is no `healthkit_bg_fetch_result`; the run disappearing is the check. |
| 6 | Tap Sync in the app with no new workouts. | No duplicates. The message says "Imported 0 Health workouts". |
| 7 | Sign out, sign in as a second test account, connect Health. | The second account gets its own first import; it does not upload the first account's runs. |
| 8 | Disconnect Health in the app, add another Health workout, wait. | No `healthkit_bg_wake` (background delivery is turned off). |
| 9 | Leave the phone locked overnight with a workout added after locking (before first unlock after reboot, if possible). | Either nothing (Health data is encrypted while locked) or `error = read_failed`; the run arrives at the next wake after unlock. No crash, no duplicate. |
| 9b | Force-quit the app (swipe it away in the app switcher), add a Health workout, wait 15 minutes. | iOS usually does not wake a force-quit app, so no event is fine. Opening the app imports the workout once. No duplicate. |
| 10 | Account switch during a pending wake. Signed in as account A with Health connected (first import done). Note B's run count in the app. In the Health app, add a running workout for today. Within 10 seconds, open RunSmart, sign out, and sign in as account B. | B's run list and B's Supabase `runs` have no new row, and B's count is unchanged. No `healthkit_workout_imported` for B. Sign back in as A and tap Sync: the workout arrives for A once (A's anchor was not moved). |

## If background wakes never arrive

- Check the entitlement is in the signed app: `codesign -d --entitlements :- <app>` lists `com.apple.developer.healthkit.background-delivery`.
- iOS throttles background delivery; Low Power Mode and Background App Refresh off both reduce or stop wakes.
- Workouts from Garmin Connect arrive only after Garmin Connect itself syncs to Health.
