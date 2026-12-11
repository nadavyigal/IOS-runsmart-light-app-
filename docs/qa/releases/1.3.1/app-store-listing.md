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
| 4 | Your run, explained plainly | Run Report for a 5 km run. Plain-language debrief and route map. Source chip reads CoachRunner. |
| 5 | Compare runs on your route | Saved-route comparison with 3 or more matched runs: Previous, Route PB, Month Avg and Trend. |

These replace all 10 current RunSmart screenshots. The files in `fastlane/screenshots/en-US/` predate the rename and must be recaptured.

## Experiment log

Tracked as `rs-aso-004` in `Agentic OS/distribution-os/experiment-log.md` once published. Fill in the App Store URL and publish time then.
