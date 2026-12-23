# CoachRunner 1.3.1 (57) TestFlight results

## December 12, 2026 · Current results

AI drafting, editing and publishing succeeded. The athlete could see the plan. Three titles showed the wrong distance. Outdoor save and comparison passed on [REDACTED-device]. Cross-device history failed on [REDACTED-device]. Health export, live deduplication and handset notification counts remain open.

Both [REDACTED-device] and [REDACTED-device] reported CoachRunner 1.3.1 (57). Most checks used mirroring on the secondary device.

| Step | Result | Evidence |
|---|---|---|
| 0 | Pass | Device inventory confirmed both builds. Both coach flags were on during the read-only check. |
| A1–A2 | Pass per Dec 11 | [REDACTED-tester] confirmed branding and My club. |
| A3 | Partial | [REDACTED-tester] reported both sends. Available evidence confirms all-athlete broadcasts only. A deleted club message cannot be ruled out. Retest club targeting with a test-only audience. |
| A4 | Partial | The eligible account received [REDACTED-health]. The exclusion worked. Consent details are [REDACTED-account]. Assignment to multiple eligible athletes remains untested. |
| A5 | Pass on retry | The new draft, edit and publish succeeded on retry. Plan details are [REDACTED-health]. The separate Redraft issue remains. Avoid replacing the live plan. |
| B1–B2 | Pass | Today showed the plan from [REDACTED-tester] and matching messages. Profile history loaded [REDACTED-health]. My coach was also verified. |
| B3 | Data passed, titles failed | Weekly matched the coach-side dates, types and targets. Detail displayed [REDACTED-health] and attribution to [REDACTED-tester]. See discrepancies below. |
| B4 | One server send, phone count unverified | One athletePlanPublished send was logged and none was pending. Delivery to the phone remains unverified. |
| B5 | Outdoor save and route passed on [REDACTED-device], partial overall | Pause, resume, finish and save worked in the stationary test. Short activity details are [REDACTED-health]. The server received the outdoor save, route and debrief. Confirm lock-screen display and outdoor pause/resume. |
| B6 | First attempt failed, Health not connected | Profile showed Disconnected on [REDACTED-device]. Connect opened Health Access. Verify workout writes separately. No permissions changed. Check export on [REDACTED-device] as well. |
| B7–B8 | Pass on retest | The report, source and totals displayed correctly. Values are [REDACTED-health]. |

### Published plan comparison on the athlete phone

| Date | Expected workout | Athlete target | Athlete title and comparison |
|---|---|---|---|
| [REDACTED-health] | [REDACTED-health] | [REDACTED-health] | [REDACTED-health] no discrepancy reported |
| [REDACTED-health] | [REDACTED-health] | [REDACTED-health] | [REDACTED-health] no discrepancy reported |
| [REDACTED-health] | [REDACTED-health] | [REDACTED-health] | [REDACTED-health] no discrepancy reported |
| [REDACTED-health] | [REDACTED-health] | [REDACTED-health] | [REDACTED-health] **mismatch** |
| [REDACTED-health] | [REDACTED-health] | [REDACTED-health] | [REDACTED-health] **mismatch** |
| [REDACTED-health] | [REDACTED-health] | [REDACTED-health] | [REDACTED-health] **mismatch** |
| [REDACTED-health] | [REDACTED-health] | [REDACTED-health] | [REDACTED-health] no discrepancy reported |
| [REDACTED-health] | [REDACTED-health] | [REDACTED-health] | [REDACTED-health] no discrepancy reported |
| [REDACTED-health] | [REDACTED-health] | [REDACTED-health] | [REDACTED-health] no discrepancy reported |
| [REDACTED-health] | [REDACTED-health] | [REDACTED-health] | [REDACTED-health] no discrepancy reported |

On build 57, Plan → Weekly disagreed with detail chips and step distances for [REDACTED-health]. In `b19be53`, `TrainingPlanRepository.swift` lines 1799 and 1856–1864 format targets to one decimal and titles to zero decimals. Use one formatter or omit distances from titles. Test whole and fractional values in list and detail. Clarify plan-week versus calendar-week numbering.

### December 12 outdoor test · [REDACTED-device] and Garmin

The simultaneous recording and native server entry were compared. Account details are [REDACTED-account] and activity details are [REDACTED-health].

| Metric | CoachRunner | Garmin Connect | Difference |
|---|---|---|---|
| Start | [REDACTED-health] | [REDACTED-health] | [REDACTED-health] |
| Distance | [REDACTED-health] | [REDACTED-health] | [REDACTED-health] |
| Moving time | [REDACTED-health] | [REDACTED-health] | [REDACTED-health] |
| Moving pace | [REDACTED-health] | [REDACTED-health] | [REDACTED-health] |

Additional timing data is [REDACTED-health]. This single comparison has no surveyed reference. Processing time prevents inferring pause time from the server write.

- **Route and save passed.** Point counts, spacing and other trace details are [REDACTED-health].
- **Coach processing passed on the server.** The debrief and coachRunFinished send were confirmed. Handset delivery remains unverified and is separate from B4.
- **Plan behavior was consistent with a free run.** Matching rules explained the outcome for [REDACTED-health].
- **Cross-device gap reproduced on [REDACTED-device].** Foregrounding did not refresh history. Observed and expected totals are [REDACTED-health]. In `b19be53`, `SupabaseRunSmartServices.swift` lines 733–751 read local runs plus Garmin. A server save alone does not populate this view. Decide whether history should follow the account across devices.
- **Duplicate handling passed in isolation.** ActivityConsolidationService and TrainingPlanRepository matching methods consolidated all 360 test combinations correctly. Inputs are [REDACTED-health]. Connection state is [REDACTED-account]. A live import and merge remain unverified.

### Remaining field evidence

1. On [REDACTED-device] check Apple Health → Workouts → Show All Data for a separate CoachRunner entry. Verify source, duration, distance and route. The prior read-only sync and history on [REDACTED-device] cannot establish export. Evidence is [REDACTED-health].
2. Reopen Report on [REDACTED-device] and check for a single run and route after sync, including any Garmin copy. Confirm outdoor pause/resume and lock-screen activity. Use existing entries.
3. Keep device results separate. A native recording and Health write on [REDACTED-device] still need their own test if required for release.

### Evidence and limits

Reconciled the test sessions with [REDACTED-account] and read-only backend evidence. The live coach_plan_draft v3 files matched `d7dbfbe` including both race fixes. The local Edge Function suite passed 279/279. It did not exercise iOS, APNs display or a live model. Original observations below predate the successful publish.

## December 11 · Original checkpoint, superseded above

Test device [REDACTED-device] used mirroring with CoachRunner 1.3.1 (57).
Date: 2026-12-11. No code changes. No build installed by the tester.
[REDACTED-tester] reported coach_v2 and coach_v2_ai enabled.
Ready-to-submit verdict: not given. A5 is blocked by a server bug that is being fixed, and B5/B6 are unfinished.

| Step | Result | Note |
|---|---|---|
| 0 | pass | [REDACTED-device] connected and reported CoachRunner 1.3.1 build 57. |
| A1 | pass | [REDACTED-tester] reported a pass. Home Screen search showed the CR icon and truncated name. Sign-in showed CoachRunner. |
| A2 | pass | My club opened without a spinner. Invite [REDACTED-invite-code] appeared with Copy code and Share. |
| A3 | pass | [REDACTED-tester] reported both sends. Sent messages were not independently reopened. |
| A4 | pass with note | Select all included [REDACTED-tester] and excluded an incompatible account [REDACTED-account]. Assignment appeared in the coach plan. Details are [REDACTED-health]. |
| A5 | blocked | Redraft opened but did not persist the edit to [REDACTED-health]. Publish reported a broken link to [REDACTED-tester]. Later drafts failed. The first validation rejected a workout after the plan. After #324 the save check rejected the race phase, allowing only base, build, peak and taper. Deleted draft persistence was not retested. |
| B1 | pass | Athlete account [REDACTED-account] showed the plan from [REDACTED-tester] and history [REDACTED-health]. |
| B2 | pass | Today and My coach showed the same two messages from [REDACTED-tester]. Message contents are [REDACTED-account]. |
| B3 | pass for the A4 workout; published plan waiting for A5 | The assigned row, attribution to [REDACTED-tester] and detail matched [REDACTED-health]. Publication still depended on A5. |
| B4 | waiting for A5 | The A5 plan is not published, so the published-plan notification count was not checked. |
| B5 | pass with note | Location permission, GPS, map, pause, resume, finish and save worked. The stationary test did not establish an outdoor track. Lock-screen text was not observed. The summary showed attribution to [REDACTED-tester]. The short activity did not appear in Report or Profile totals. Activity details are [REDACTED-health]. |
| B6 | fail | Apple Health did not list the new entry. Profile stayed Disconnected. History is [REDACTED-health]. |
| B7 | pass | The report opened with CoachRunner branding and source attribution. Activity details are [REDACTED-health]. |
| B8 | pass | The Report header totals were consistent. Values are [REDACTED-health]. |
