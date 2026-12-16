# CoachRunner 1.3.1 (57) TestFlight results

## December 16, 2026 · Where the open items stand

The live release is CoachRunner 1.3.1, released Dec 14. The submission record shows build 60. The Dec 12 tables below describe build 57.

"Build 60" results come from the founder's work-session record of Dec 14 (all 7 device checks of PR #333 passed). This repo holds no per-check evidence, and they were not rerun on Dec 16.

| Open item | Status on Dec 16 | Basis |
|---|---|---|
| Three workout titles with wrong distance | Pass (build 60) | Fixed in `2285f96`, unit tests, device check 4 |
| Run history on the second iPhone | Pass (build 60) | Device check 1 |
| Apple Health export of a new outdoor run | Pass (build 60) | Device check 5 |
| (a) "Nadav published your plan" on the athlete phone | Pass | Founder saw it on Dec 16 (founder report, no screenshot). One server send logged Dec 11 |
| (b) Dec 12 run in Apple Health on the iPhone 17 | Pass | Founder screenshot Dec 16: source CoachRunner, start 8:26:15, duration 52m 58s. Garmin Connect wrote its own copy on Dec 16 (start 8:26:45, 52m 40s). Route map not checked |
| Report counts the Dec 12 run once, now that Health holds both copies | Pass | Founder report Dec 16: one Dec 12 run on the iPhone 17 |
| (c) Lock screen display, outdoor pause and resume | Not run | Not among the build 60 checks |
| Club-only broadcast targeting | Not run | Needs a test-only audience and a send |
| Assignment to two eligible athletes | Not run | Needs a second eligible test athlete |

## December 12, 2026 · Build 57 results

The AI draft, edit and publish flow succeeded. The athlete sees the published plan. Three workout titles give the wrong distance. The iPhone 17 outdoor run saved and closely matched Garmin. The iPhone 13 did not show that run. Apple Health export, the live duplicate check and the notification count on the phone remain open.

Both the physical iPhone 13 and iPhone 17 reported CoachRunner 1.3.1 (57), `com.runsmart.lite`. Device checks below used the iPhone 13 through Mirroring unless indicated. Times are Israel local time. No builds installed, app or server code changed, permissions granted, broadcasts sent or plans republished during this review.

| Step | Result | Evidence |
|---|---|---|
| 0 | Pass | Device inventory confirmed both builds. Both coach flags were on during the read-only check. |
| A1–A2 | Pass per Dec 11 | Founder and Cursor checked branding and My club. |
| A3 | Partial | Founder reported both sends. Two broadcasts from Dec 11 remain, both addressed to all athletes. No club-specific row remains. A deleted message cannot be ruled out. Verify “Message this club” with a test-only audience before crediting club targeting. |
| A4 | Partial | The compatible athlete received Easy 5 km. The second was ineligible. The roster has one active v2 consent out of two. The exclusion worked, but assignment to two eligible athletes remains untested. |
| A5 | Pass on retry | Cursor's second session confirmed a new AI 5K draft, edit and publish. Version 3 published Dec 11 at 17:49:08. The Saturday recovery edit persisted. There are 30 locked workouts on 30 dates within Dec 12–Feb 26. The last is 5 km race pace on Feb 20. The earlier Redraft issue remains separate. Avoid replacing the live plan. |
| B1–B2 | Pass | Today showed the athlete, Nadav's plan, and the same two messages. The profile loaded one run, 5 km, 30m. Cursor also verified My coach. |
| B3 | Data passed, titles failed | Cursor checked the A4 workout before publication. On Dec 12 the athlete's Weekly view matched the ten dates, types and target distances recorded by Cursor on the coach side. The 3 km Recovery Run detail showed From Nadav, Updated, 20–30 min. See discrepancies below. |
| B4 | One server send, phone count unverified | Exactly one matching athletePlanPublished log entry, item count 1, outcome sent. No pending publish push. This records acceptance for at least one device. The athlete was signed out of this phone during publication. Check Notification Center for “Nadav published your plan” around 17:50 on Dec 11. Absence now is inconclusive. A repeat requires an athlete signed in during publish on a separate device. |
| B5 | Outdoor save and route passed on iPhone 17, partial overall | Pause, resume, finish and save worked Dec 11. Server row confirmed 0 km, 4,922 seconds, route status too_short. The coach saw an extra 0 km run. The archived extension is named “Run from CoachRunner”. On Dec 12 the server received the outdoor run, shared route and debrief. Lock-screen display and outdoor pause/resume still need confirmation. |
| B6 | First attempt failed, Health not connected | On Dec 12 the iPhone 13 Profile still showed Disconnected. Connect opened Health Access. Energy, distance and route writes appeared off. Workouts was absent from the visible write choices. Verify it separately in Health. No permissions changed. The iPhone 17 owner reported allowing Health access before recording. Check the existing Dec 12 entry on the 17 for export. |
| B7–B8 | Pass on retest | Dec 8 report shows CoachRunner Run Report, CoachRunner, 5.00 km, 30:00, pace 6:00. Report shows one run and 30m. |

### Published plan comparison on the athlete phone

| Date | Expected workout | Athlete target | Athlete title |
|---|---|---|---|
| Dec 12 | Recovery 3 km | 3.0 km | Recovery Run |
| Dec 14 | Intervals 3 km | 3.0 km | Interval Session |
| Dec 17 | Long 4 km | 4.0 km | Long Run 4 km |
| Dec 19 | Easy 3.5 km | 3.5 km | **Easy 4 km** |
| Dec 21 | Tempo 3.5 km | 3.5 km | **Tempo 4 km** |
| Dec 24 | Long 4.5 km | 4.5 km | **Long Run 4 km** |
| Dec 26 | Easy 4 km | 4.0 km | Easy 4 km |
| Dec 28 | Intervals 3.5 km | 3.5 km | Interval Session |
| Dec 31 | Long 5 km | 5.0 km | Long Run 5 km |
| Jan 2 | Easy 3 km | 3.0 km | Easy 3 km |

On build 57, open Plan → Weekly → Dec 19. The detail title says “Easy 4 km” while the chip and Easy Run step both say 3.5 km. In the archive source `b19be53`, `TrainingPlanRepository.swift` lines 1799 and 1856–1864 format the target to one decimal and the title to zero decimals. Use one formatter or omit the distance from titles. Test 3.5, 4, and 4.5 km in both list and detail. Separately, Today calls this Week 1 of 11, while Weekly Review labels Dec 13–19 Week 3 by calendar month. Clarify which numbering the athlete should see.

### December 12 outdoor test · iPhone 17 and Garmin

The owner recorded simultaneously. Garmin Connect showed the matching run at 08:26. CoachRunner stored a single native run under the test athlete at 09:19:42. Both had the same start minute. The server column completed_at holds the start time for this build. Duration is moving time.

| Metric | CoachRunner | Garmin Connect | Difference |
|---|---|---|---|
| Start in Israel | 08:26:15 | 08:26, minute precision | Same minute |
| Distance | 9.239 km | 9.17 km | About +69 m (+0.75%) |
| Moving time | 52:58 | 52:39 | +19 s |
| Moving pace | 5:44/km | 5:44/km | Same displayed pace |

Garmin also showed 52:40 elapsed and 5:45/km overall. The close agreement is for one outing. Neither device provides a surveyed reference. The interval between the start and server write includes processing and cannot establish pause time.

- **Route and save passed.** The shared route had 512 valid points, with median spacing about 17 m and a maximum of 29 m. No large spatial jump appeared in this sample. The shared line measured about 8.54 km. Build 57 strips areas around the start and finish and downsamples to 512 points. This line cannot verify full track length or unlocked vs locked performance. No coordinates retained here.
- **Coach processing passed on the server.** One matching debrief and one coachRunFinished event with outcome sent. Handset receipt remains unverified. This is separate from the B4 plan notification.
- **Plan behavior was consistent with a free run.** No workout link. The 3 km recovery target remained open. The actual distance exceeded the 1.5 km matching tolerance for that target.
- **Cross-device gap reproduced on iPhone 13.** Around 10:21 the same athlete's Runs and Reports still showed only Dec 8, 5.0 km and 30m, including after foregrounding. The source at b19be53 reads local runs plus Garmin for this list (SupabaseRunSmartServices.swift, lines 733–751). A server save alone does not populate this view. With both eligible records local, the expected totals would be 2 runs, 14.2 km and 1h 22m, excluding the stationary test. Decide whether history should follow the account across devices.
- **Duplicate handling passed in isolation.** Ran the release ActivityConsolidationService plus the matching methods from TrainingPlanRepository in Swift using minimal model fixtures and the two measured summaries. All 360 combinations gave one activity for today (60 possible Garmin start seconds × two durations × Garmin, Health copy, or both). These are test inputs. There was no linked Garmin connection or Garmin activity row on the test athlete or coach account during this check, and no second source was present for this run in the athlete's server history. A live import and merge remain unverified.

### Remaining field evidence

1. On the iPhone 17 check Apple Health → Workouts → Show All Data for a CoachRunner entry around 08:26, separate from any Garmin entry. Verify the source, duration, distance and available route. The 08:03 pre-run sync showing zero imported workouts assessed reads only. Apple Health on the iPhone 13 still showed Nov 20 as newest at review time, which cannot establish export on the 17.
2. On the 17 reopen Report and confirm the run and route appear once. If a Garmin copy is available after sync, recheck the run count. Confirm whether pause/resume was exercised outdoors and whether “Run from CoachRunner” appeared on the lock screen. No repeat run is needed to check existing entries.
3. Keep the devices separate. A native recording and Health write on the iPhone 13 still need their own test if required for release.

### Evidence and limits

Reconciled Cursor sessions “CoachRunner 1.3.1 testing” and “CoachRunner TestFlight testing” with the mirrored athlete account and read-only backend data. The live coach_plan_draft v3 files matched `d7dbfbe` including both race fixes. The local Edge Function suite passed 279/279 with environment and repository read access. This suite does not exercise iOS, APNs display or a live model. The original observations below predate the successful publish.

## December 11 · Original checkpoint, superseded above

Device: iPhone 13, driven through iPhone Mirroring. App: CoachRunner, `com.runsmart.lite`, 1.3.1 (57).
Date: 2026-12-11. No code changes. No build installed by the tester.
Flags: coach_v2 and coach_v2_ai reported ON by the founder.
Ready-to-submit verdict: not given. A5 is blocked by a server bug that is being fixed, and B5/B6 are unfinished.

| Step | Result | Note |
|---|---|---|
| 0 | pass | iPhone 13 connected. `com.runsmart.lite` is CoachRunner 1.3.1 build 57. |
| A1 | pass | Founder reported pass. Home Screen search later showed the CR icon labeled CoachRu.... Sign-in screen title is CoachRunner. |
| A2 | pass | Profile > My club opened with no endless spinner. Invite code visible (redacted, public repo), with Copy code and Share. |
| A3 | pass | Founder reported pass after sending a message to all athletes and a message to one club. Sent messages were not independently reopened. |
| A4 | pass with note | Workout for several athletes, Easy run · 5 km on Sat 12 Dec. Select all included only מתאמן של נדב. Athlete · joined 20 Nov showed "Can't add: needs the latest CoachRunner". Result: Added for 1. Skipped 0. Coach athlete plan later showed 12 Dec Easy run 5 km, Set by you. The skipped athlete is on the App Store version, and the coach is not a pilot coach. |
| A5 | blocked | Blocked by a server bug that is being fixed. Do not draft again yet. Earlier failure: Redraft with AI opened the draft form (Goal 5K), the existing weeks stayed, a Tuesday edit did not persist, and publish was blocked with "מתאמן של נדב is no longer linked to you, so this draft can't be published." Later drafts failed with "Couldn't draft. Try again." Production logs: 2026-12-11 09:40:22 UTC, function version 1, invalid_plan detail "workouts[30]: after the plan". After PR #324 / function version 2: 11:06:05 UTC and 11:07:52 UTC, coach_plan_draft_failed reason store detail invalid_workout. Postgres detail training_phase from coach_save_ai_plan_draft. A generated phase labeled race is rejected by the save check, which allows base, build, peak, and taper. Known app bug, not retested: Redraft with AI keeps showing the old deleted draft. |
| B1 | pass | Athlete account מתאמן של נדב. Plan is present: "Coached by Nadav · Nadav's plan for you", week DEC 6–12, with workouts listed. Run history is present. Report shows 1 running activity, Run 8 Dec 2026 at 10:55, 5.0 km, source CoachRunner. Profile totals: 1 run, 5 km, 30m. Today last run: CoachRunner Run Report, 8 Dec 2026, 5.00 km, 6:00. No missing run was observed against those totals. |
| B2 | pass | Today "Messages from Nadav" shows "Hi there" and "Tf57 all athletes check" (No reply). My coach "Messages from Nadav" shows the same two messages. |
| B3 | pass for the A4 workout; published plan waiting for A5 | Saturday row on the athlete plan: Easy 5 km · 5.0 km, From Nadav, Updated. Detail: SAT 12 DEC, title Easy 5 km, 5.0 km, 25–35 min, Easy, "Easy run · 5 km". The published-plan part of B3 is waiting for A5. |
| B4 | waiting for A5 | The A5 plan is not published, so the published-plan notification count was not checked. |
| B5 | pass with note | Free Run started after location permission was allowed while using the app. Recording began, the GPS chip was visible, and the Map tab showed the current location. Distance stayed 0.00 km because the phone stayed still, so an outdoor GPS track was not produced. Pause showed Paused at moving time 00:27. Resume continued, and moving time later reached 03:12 and beyond. Lock-screen Live Activity text "Run from CoachRunner" was not observed. The run was finished on the phone and saved. The summary showed ACTIVITY SAVED, Afternoon Run, 11 Dec 2026 at 13:23, 0.00 km, moving time 1:22:02, elev gain 0 m, a completed-route map with a Finish pin, Shared with Nadav, source chip CoachRunner, and "Your run report is saved." Done was tapped. Afterward, Report still listed 1 running activity, the 8 Dec 2026 run, and totals stayed at 5.0 km, 1 run, Moving time 30m. Profile totals stayed at 1 run, 5 km, 30m. The saved short activity was not shown in that list. |
| B6 | fail | The new run does not appear in Apple Health. Health > Activity > Workouts > Show All Data lists the newest workout as 52m 16s on 20 Nov at 8:40. No workout dated 11 Dec is listed. Profile HealthKit stayed Disconnected, with "Allow Health access to sync workouts." The 8 Dec run is also absent from that Health list. |
| B7 | pass | Opened the 8 Dec 2026 report on the athlete account. Sheet title "Run Report". Report title "CoachRunner Run Report". Source chip "CoachRunner". List row source CoachRunner. RunSmart was not shown. Moving time on the report was 30:00. |
| B8 | pass | Report header Moving time 30m for 1 run and 5.0 km. The value is sane. |
