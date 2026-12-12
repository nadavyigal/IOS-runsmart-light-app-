# CoachRunner 1.3.1 App Store listing (en-US)

Drafted 2026-12-11. The listing text is in `fastlane/metadata/en-US/`. Nothing has been entered in App Store Connect yet; the founder pastes or uploads it with 1.3.1 (57).

Why: on 2026-12-11 the US store still showed "RunSmart: AI Run Coaching" 1.3.0, with the RunSmart description and 10 RunSmart screenshots. Coach tools are pilot-gated, so the public copy covers runners only.

## Field changes

| Field | Length | Change |
|---|---|---|
| Name | 29 / 30 | Unchanged: `CoachRunner: AI Running Coach` |
| Subtitle | 30 / 30 | `Plans that adapt, GPS tracking`. No word repeats the name. |
| Promotional text | 155 / 170 | Leads with the rename. |
| Keywords | 97 / 100 | Removed Garmin (connection paused), HealthKit (Apple trademark), coach and GPS (already in name or subtitle). |
| Description | 1451 / 4000 | Rename line first. Garmin line dropped. Medical disclaimer kept. No in-app purchases, so no subscription terms. |
| What's New | 218 / 4000 | Runner-facing only: rename and fixes. Coach features left out (pilot-gated). |

## Screenshot brief (5 slots)

Capture from 1.3.1 (57) with `fastlane/scripts/capture-app-store-screenshots.sh`. Use 6.9-inch (iPhone 17 Pro Max, 1320x2868) and the iPhone 17e set. Use a demo runner account with no coach linked.

In every slot: no "RunSmart" text, no coach badge or "Coached by" chip, no Garmin, no real names.

| Slot | Caption | Screen and state |
|---|---|---|
| 1 | Know what to run today | Today tab. A planned easy run for today, the reason it fits today, and the route suggestion card. |
| 2 | A plan that fits your week | Plan tab, current week. Easy, rest and a long run, with one day marked done. |
| 3 | Record every run with GPS | Run in progress, recorded outdoors so distance and the route line are real (not 0.00 km). Map, pace, time and GPS chip visible. |
| 4 | Every run, mapped and saved | Run Report for the 5.2 km Park Loop run: summary, route map, Saved Route chip. Source chip reads CoachRunner. |
| 5 | Compare runs on your route | Same report scrolled to the Benchmark Route card: Previous, Route PB, Month Avg, Trend and the three plain-language lines. |

These replace all 10 current RunSmart screenshots.

Slot 4 caption changed on 2026-12-12 from "Your run, explained plainly": the demo report has no generated coach debrief, and the plain-language lines sit in slot 5.

## How the 2026-12-12 captures were made

Screenshot mode (`-RUNSMART_SCREENSHOT_MODE`, Debug only) uses its own demo runs: all recorded in CoachRunner, none today, three on the Park Loop saved route. The script sets a demo weight so Run shows calories. Status bar set with `xcrun simctl status_bar <udid> override --time 9:41 --batteryState charged --batteryLevel 100`.

1. Slots 1 and 2: `fastlane/scripts/capture-app-store-screenshots.sh`.
2. Slot 3: `xcrun simctl privacy <udid> grant location-always com.runsmart.lite`, then `xcrun simctl location <udid> start --speed=3.5 --interval=1 32.0853,34.7818 32.0880,34.7822 32.0905,34.7840 32.0925,34.7865 32.0940,34.7895 32.0950,34.7930 32.0945,34.7965 32.0925,34.7990`. Tap Start Run, wait about 7 minutes (1.5 km), capture the Stats view. The Map view shows no tiles in the simulator.
3. Slots 4 and 5: Report tab, open the newest 5.2 km run, pull the sheet to full height. Capture the top, then scroll to the Benchmark Route card.

Status 2026-12-12: both sets are done, 6.9-inch (iPhone 17 Pro Max, 1320x2868) and 6.1-inch (iPhone 17e, 1170x2532). On slot 5, keep the "Coach report" card below the bottom edge.

## Experiment log

Tracked as `rs-aso-004` in `Agentic OS/distribution-os/experiment-log.md` once published. Fill in the App Store URL and publish time then.
