---
name: verify
description: Check a CoachRunner iOS change by running the app in the iOS Simulator in demo mode and trying to break the changed screen. Use before committing or shipping any change a runner or coach can see or feel. Not for docs or test-only changes.
---

# Verify (CoachRunner iOS)

`scripts/check.sh` proves the app builds and the tests pass. This proves the change works.

## 1. Pick the size
- **Small** (copy, one view, one style): the changed screen only.
- **Normal** (a flow, state, sync, run recording): the changed flow end to end, then step 3.
- Already verified this session and nothing relevant changed since? Say so and stop.

## 2. Run it
In Claude Code, attach the iOS Simulator tools to watch and tap, but never use their `launch`: it cannot pass flags, so it opens the real app with live services instead of demo mode. Always build and launch with these commands. Keep one simulator booted, or replace `booted` with its id.

```bash
xcodebuild -project "IOS RunSmart app.xcodeproj" -scheme "IOS RunSmart app" -destination 'generic/platform=iOS Simulator' -derivedDataPath build/verify -quiet build &&
APP="build/verify/Build/Products/Debug-iphonesimulator/IOS RunSmart app.app" &&
ID=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist") &&
xcrun simctl install booted "$APP" &&
xcrun simctl privacy booted grant location "$ID" &&
xcrun simctl location booted set 32.0853,34.7818 &&
xcrun simctl launch --terminate-running-process booted "$ID" -RUNSMART_DEMO_MODE -INITIAL_TAB Today &&
xcrun simctl io booted screenshot build/verify/screen.png
```

Demo mode is DEBUG only. It uses made-up data and skips sign-in. Always pass it, and use a clean simulator: nobody signed in, no outside service connected (`xcrun simctl create` makes one). Do not tap "Use Apple Health weight". A run starts by itself only when location is allowed, which is why the commands grant it.

| Add to `-RUNSMART_DEMO_MODE` | Opens |
|---|---|
| `-INITIAL_TAB <name>` | `Today`, `Plan`, `Run`, `Report` or `Profile` |
| `-OPEN_SECONDARY recovery` | Recovery; also `wellnessTrends`, `addActivity`, `routeCreator`, `routeSelector`, `garminConnect` |
| `-INITIAL_TAB Run -AUTO_START_RUN -DEMO_GUIDE_INTERVALS` | A run with short intervals |
| `-INITIAL_TAB Run -AUTO_START_RUN -DEMO_TARGET_PACE` | A run with a pace target |

Wait until real content shows before you take a screenshot. A fresh install opens the calorie estimate sheet over the first run: tap Done to see the run.

## 3. Try to break it
Pick what fits the change:
- Run recording: start, pause, resume, send the app to the background, finish. Then discard another from the finish sheet on the live run screen. The saved run must match what was on screen.
- Largest text size, then a small iPhone. Nothing may sit under the tab bar.
- An athlete with a human coach and one without. The human coach's workout is never changed by the AI. Demo mode has no coach screens; use the unit tests and say so.
- Sign out and in as someone else: nothing from the first account may show. Demo mode cannot prove this; use the unit tests and say so.

## 4. Report
Say what you opened, what you did and what it showed, with a screenshot of the changed screen. Name what only a real iPhone can prove (GPS, background recording, HealthKit, Garmin, push) and leave it as a founder step. If it did not build, give the error.
