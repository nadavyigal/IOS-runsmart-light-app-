# C8.9 calendar screenshots

iPhone 17 simulator, iOS 26.5. The test uses a fictional athlete, a Monday training-week start, and a plan ending December 6.

- [Default four-week calendar](calendar-default.png)
- AX5 agenda, in order [page 1](calendar-ax5-1.png), [page 2](calendar-ax5-2.png), [page 3](calendar-ax5-3.png), [page 4](calendar-ax5-4.png)

The fixture includes a completed workout, an athlete skip, an athlete move, a queued workout and a week after the plan ends. The calendar and agenda render the same dates.

To regenerate the screenshots, run `CoachCalendarScreenshotTests/testWriteCalendarScreenshots` on a simulator with `TEST_RUNNER_COACH_CALENDAR_SHOTS` set to an output directory.
