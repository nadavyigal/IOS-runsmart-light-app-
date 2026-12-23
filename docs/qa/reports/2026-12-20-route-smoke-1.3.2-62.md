# Physical-device route smoke: CoachRunner 1.3.2 (62)

**Result:** Pass. Closed 2026-12-23.
**Run date:** 2026-12-20, outdoor run by the founder.
**Build:** 1.3.2 (62) from TestFlight, the same build number that went live later that day.
**Device:** physical iPhone (`iPhone18,3`).

The founder reports everything working. The steps below were checked on 2026-12-23 against the production database and PostHog. Times are Israel local time. No coordinates are kept here.

| Step | Result | Evidence |
|---|---|---|
| Record | Pass | `run_started` at 08:48:37, app version 1.3.2, build 62. |
| Save | Pass | Run saved to the server at 09:42:09: 9.28 km, 53:25, GPS route with 512 points. `run_completed` at 09:42:17. Run debrief created. |
| Benchmark | Pass, set on an earlier build | A 9.24 km route recorded 2026-12-12 was saved and made a benchmark on 2026-12-13. |
| Re-run | Pass | The 2026-12-20 run covered that route again: 9.28 km against 9.24 km. |
| Compare | Pass | `benchmark_viewed` at 09:42:07 with `comparison_type = Matched` and `has_history = true`. This event fires from the comparison card. It fired again on 2026-12-23 at 07:13, still build 62. |

## Limits

- Saving a new route and making it a benchmark was not repeated on build 62.
- Reinstall, account switching and history restore are not part of this test. They stay open in issue #331.
- One run, one device.
