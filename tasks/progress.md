# 2026-12-26: Permission prompts only when the runner asks

Current Phase: 1.3.2 (62) live. 1.3.3 waits in PR 345; this change sits on top of it.
Active Story: Reminder prompt only after a tap, "Allow GPS" opens Settings after a refusal, first-run screen has "Not now".
Next Recommended Story: Merge PR 345, then point this PR at main, mark it ready and let CI run.
Blockers: PR 345 is not merged. One real iPhone check: both Settings buttons should land on the app's own page.
Last Validation: Full check at 442bde4: 2,076 passed, 0 failed, 57 skipped. Independent re-review: pass with notes.
Last Updated: 2026-12-26

# 2026-12-24: Release 1.3.3, second review round

Current Phase: 1.3.2 (62) live. Release 1.3.3 (63) is being built on branch release/1.3.3-63.
Active Story: Second review round done: offline runs are sent, short runs have their own reports, report and plan agree.
Next Recommended Story: Both reviewers on the final head, then the release PR.
Blockers: None.
Last Validation: Ten suites on this change: 434 passed, 0 failed, iOS 26.5. Full check at ecf9f10: 2,048 passed, 0 failed, 57 skipped.
Last Updated: 2026-12-24

# 2026-12-24: Release 1.3.3 branch started

Current Phase: 1.3.2 (62) live. Branch release/1.3.3-63 holds the map switch and GPS accuracy fix.
Active Story: Audit trust fixes for 1.3.3. Designs settled, no fix code written yet.
Next Recommended Story: Weekly card per account (F02), then offline launch (F01); see docs/plans/2026-12-24-release-1.3.3-handoff.md.
Blockers: Bash firewall refuses shell edits under Services/Production; needs the founder's yes.
Last Validation: check.sh --fast passed 2026-12-24 (build only). Unit tests not run on this branch.
Last Updated: 2026-12-24

# 2026-12-24: Share Run map switch, off by default

Current Phase: 1.3.2 (62) live. Share Run map switch built for 1.3.3, PR open.
Active Story: Share Run shows no map until "Include route map" is on; first and last 200 m stay trimmed.
Next Recommended Story: Merge the switch, then ship it in 1.3.3 so the live store text is true.
Blockers: None. This replaces #338; the store description needs no change.
Last Validation: Full suite on iOS 26.5, two simulators: 1,967 passed, 0 failed, 52 skipped. Script tests 10/10.
Last Updated: 2026-12-24

# 2026-12-23: Run report ignores invalid GPS accuracies

Current Phase: 1.3.2 (62) live. Run report accuracy fix is in an open PR, not released.
Active Story: Run report request leaves negative GPS accuracies out of its first, last and average values.
Next Recommended Story: Decide the Share Run map privacy mismatch (#338) before 1.3.3.
Blockers: The #338 decision is founder-only. This fix needs one independent AI review before merge.
Last Validation: check.sh 2026-12-23 on iPhone 17 Pro simulator: 1,967 passed, 0 failed, 52 skipped.
Last Updated: 2026-12-23

# 2026-12-23: Route smoke passed on 1.3.2 (62)

Current Phase: 1.3.2 (62) live since 2026-12-20. Physical-device route smoke passed.
Active Story: None in progress.
Next Recommended Story: Decide the Share Run map privacy mismatch (#338) before 1.3.3.
Blockers: The #338 decision is founder-only.
Last Validation: Founder's 2026-12-20 outdoor run on build 62, checked in Supabase and PostHog. Report: docs/qa/reports/2026-12-20-route-smoke-1.3.2-62.md.
Last Updated: 2026-12-23

# 2026-12-21: CoachRunner 1.3.2 (62) live

Current Phase: 1.3.2 (62) live on the App Store since 2026-12-20 21:17 UTC.
Active Story: None in progress. Next is the physical-device route smoke on build 62.
Next Recommended Story: Decide the Share Run map privacy mismatch (#338) before 1.3.3.
Blockers: Physical-device smoke and the #338 decision are founder-only.
Last Validation: App Store lookup 2026-12-21 05:55:56 UTC, version 1.3.2, released 2026-12-20T21:17:12Z.
Last Updated: 2026-12-21

# 2026-12-20: CoachRunner 1.3.2 (62) ready for review

Current Phase: 1.3.2 (62) on TestFlight; founder says it looks good. PR #336 merged with main, conflict in this file only.
Active Story: Founder merges PR #336 and submits 1.3.2 (62) for App Review in App Store Connect.
Next Recommended Story: Physical-device route smoke (record, save, benchmark, re-run, compare) if not already done on build 62.
Blockers: Merge and App Store Connect submit are founder-only.
Last Validation: Merge of origin/main is clean apart from this file; CI reruns on push. No new device test this session.
Last Updated: 2026-12-20

# 2026-12-19: scripts/check.sh and REVIEW.md (iOS)

Current Phase: Agent guardrails Wave 2: one pre-done check command plus review rules in every product repo.
Active Story: scripts/check.sh (script tests, migration names, xcodebuild test like CI with xcresult proof; --fast builds only), AGENTS.md pointer, REVIEW.md.
Next Recommended Story: Wave 3 in a week: Stop hook that runs check.sh, verify skill, sandbox trial.
Blockers: none. Opus and Sonnet reviewed; migration history check added in a83ec6c.
Last Validation: 2026-12-19 check.sh green in 434s cold: 1,958 passed, 0 failed, 52 skipped (iPhone 17 Pro); --fast 173s. After fix: --fast 22s, 57 migrations checked against origin/main.
Last Updated: 2026-12-19

# 2026-12-18: CoachRunner 1.3.2 (62)

- Cleaned the App Store listing and invite guide. Kept the existing domain, invite links and safety disclaimer.
- Review requests follow distinct completed runs at milestones 1, 3 and 6, with an active scene, a 30-day cooldown and a quiet period for legacy installs.
- Release simulator build passed (93 warnings outside the changed files). All 40 targeted tests passed on iPhone 17 Pro, iOS 26.5. All nine metadata files passed the listing checks.
- Build 61 was verified on device. Build 62 needs a new upload by the founder. PR #336 stays open.

# 2026-12-17: CoachRunner 1.3.2 (61) candidate

Current Phase: Version bump to 1.3.2 (61) on release/1.3.2-61; ships the Route Pin look.
Active Story: Full local test run, then PR and founder yes for TestFlight upload.
Next Recommended Story: Upload to TestFlight, check icon and launch screen on a real iPhone, then App Store Connect rename and screenshots.
Blockers: Founder yes for upload; App Store Connect name, listing and screenshots are founder-only.
Last Validation: Simulator build of main checked (onboarding is pink); full suite 2,007 run, 52 skipped, 0 failed.
Last Updated: 2026-12-17

# 2026-12-16: CoachRunner brand verification (iOS)

Current Phase: Brand PR #335 open, unmerged.
Active Story: Full local test run, leftover RunSmart text and visual checks.
Next Recommended Story: Founder checks screenshots, merges, and ships the icon in the version after 1.3.1.
Blockers: Founder yes; CI macOS runner queue.
Last Validation: Full local suite 1,958 passed, 0 failed, 52 skipped; simulator screens checked.
Last Updated: 2026-12-16

# 2026-12-16: CoachRunner Route Pin brand (iOS)

Current Phase: Brand PR open on brand/coachrunner-route-pin, unmerged.
Active Story: Apply the Route Pin kit to icons, logos, social tags and colour tokens.
Next Recommended Story: Founder checks the screens, then decides on remaining "RunSmart" copy.
Blockers: Founder review and merge.
Last Validation: Simulator build and 35 brand, share and widget tests passed; full suite not run.
Last Updated: 2026-12-16

# 2026-12-14 · CoachRunner 1.3.1 (60) candidate

Current Phase: Release verification from 26567741. See the build 60 PR for archive and export results.
Active Story: Restore owner history, correct shares and fractional plan distances, and distinguish Health writes from sync status.
Next Recommended Story: Run the six device checks and saved-route benchmark check on iPhone 13 and iPhone 17.
Blockers: Physical Health delivery, cross-device history and coach access need confirmation. Founder owns merge, upload and submission.
Last Validation: iPhone Air on iOS 26.5 passed 1,958 tests with 52 skipped and 0 failed. Demo screens and three exports are in docs/qa/releases/1.3.1-60.
Last Updated: 2026-12-14

# 2026-12-13 · TestFlight 1.3.1 (59) candidate

Current Phase: Build 58 remains on hold. Prepare build 59 from PR #332 for internal testing only.
Active Story: Keep the anchor and local runs unchanged when the one-run historical refresh fails, so manual sync can retry the 180-day read.
Next Recommended Story: Check an in-place upgrade and Health sync on the affected iPhone. Keep #331 open for server history.
Blockers: No App Store submission or merge authorized. Previously quarantined rows still require ownership evidence.
Last Validation: Independent reviews of 5f4f4bc found one P1. Added retry and stale account pin tests. Record final suite and review results with the release artifacts.
Last Updated: 2026-12-13

# 2026-12-13 · Build 58 on hold after missing history report

Current Phase: Hold 1.3.1 (58). Upgrade and HealthKit fixes on `codex/upgrade-history-restore` from a350933.
Active Story: Protect legacy history before the first account-scoped read or write. Recover the manual Health import window when local history has zero or one run.
Next Recommended Story: Review the PR and verify a signed-in 1.3.0 upgrade and the affected TestFlight device before shipping build 59.
Blockers: Exact device cause unconfirmed. Previously quarantined data needs ownership evidence. Full server restoration remains open in #331.
Last Validation: iPhone Air iOS 26.5 full unit suite passed with 1,946 passed, 52 skipped and 0 failed, including seven new regression tests. No physical device recovery verified.
Last Updated: 2026-12-13

# 2026-12-13 · GPS recorder account isolation

Current Phase: Run history isolation merged in PR #328. GPS recorder follow-up on `codex/run-recorder-account-isolation`.
Active Story: Recover only the active owner's checkpoint, stop the recorder and Live Activity on account changes, clear the deleted owner's checkpoints, and pin post-run work.
Next Recommended Story: Independent review of the follow-up PR.
Blockers: Review of the follow-up head is pending.
Last Validation: Full iOS suite on iPhone Air with iOS 26.5. 1,939 passed, 52 skipped, 0 failed.
Last Updated: 2026-12-13

# 2026-12-12: Run history kept per account

Current Phase: 1.3.1 (57) in TestFlight; App Store submission held until this fix ships in a new build.
Active Story: PR: local run history stored per signed-in account; old rows go to the account signed in at update.
Next Recommended Story: Founder two-account check on simulator or device, merge, new build. Then restore history from the server runs table.
Blockers: Two-account sign-in check not run by the agent (production login). Weight setting still shared per phone.
Last Validation: Both independent reviews' 5 P1s fixed (remote identity, Garmin sync, recorder, Health, deleted account); 1974 tests, 0 failed.
Last Updated: 2026-12-12

# 2026-12-12: CoachRunner 1.3.1 App Store screenshots (6.9 and 6.1-inch)

Current Phase: CoachRunner 1.3.1 build 57 TestFlight check; listing text and both screenshot sets ready on branches.
Active Story: Screenshot-mode demo runs (no Garmin, route comparison); 5 Pro Max and 5 iPhone 17e captures done.
Next Recommended Story: Merge #326 then #327; founder uploads listing text and both screenshot sets with 1.3.1.
Blockers: A5 server bug; B6 Health export fail.
Last Validation: Full suite 1896 pass, 0 fail, 52 skipped; ScreenshotDemoRunsTests 4/4; 10 PNGs at 1320x2868 and 1170x2532.
Last Updated: 2026-12-12

# 2026-12-11: CoachRunner 1.3.1 App Store listing drafted

Current Phase: CoachRunner 1.3.1 build 57 TestFlight check on iPhone 13; listing copy ready.
Active Story: en-US listing text in fastlane/metadata, screenshot brief in docs/qa/releases/1.3.1/app-store-listing.md. Not entered in App Store Connect.
Next Recommended Story: Fix A5 server bug and B6 Health sync, recapture 5 screenshots, then founder enters listing and submits 1.3.1.
Blockers: A5 server bug; B6 Health export fail; screenshots not captured yet.
Last Validation: All fields within Apple limits (subtitle 30/30, keywords 97/100); code-reviewer PASS on claims vs source.
Last Updated: 2026-12-11

# 2026-12-11: AI plan draft race phase fix

Current Phase: 1.3.1 (57) in TestFlight device testing.
Active Story: PR for coach_plan_draft: save the "race" phase as taper. PR #324 is merged and deployed.
Next Recommended Story: Founder yes to merge and deploy, retest A5, then published-plan B3 and B4.
Blockers: Fix not deployed. Redraft with AI keeps showing the deleted draft in build 57.
Last Validation: deno test 279 passed; real save, edit, publish passed on a throwaway Postgres. Live model not run.
Last Updated: 2026-12-11

# 2026-12-11: AI plan draft race-week fix

Current Phase: 1.3.1 (57) in TestFlight device testing.
Active Story: PR for coach_plan_draft: drop runs dated after race day instead of failing the draft.
Next Recommended Story: Founder yes to merge and deploy, retest A5, then B1 to B8. Fix Redraft screen in 1.3.2.
Blockers: Edge function not deployed. Redraft with AI keeps showing the deleted draft in build 57.
Last Validation: deno test supabase/functions, 278 passed; deno lint clean. Not tried against the live model.
Last Updated: 2026-12-11

# 2026-12-10: CoachRunner 1.3.1 (57) release bump

Current Phase: 1.3.0 (56) in App Review. 1.3.1 (57) bump on `release/1.3.1-57` from main 43424e4.
Active Story: Release PR: MARKETING_VERSION 1.3.1, CURRENT_PROJECT_VERSION 57 in all six configs; What's New draft for founder review.
Next Recommended Story: Founder merge yes, archive build 57, real-device coach QA, then founder uploads and submits.
Blockers: Founder review of What's New. coach_v2_ai prod value unverified (AI draft line depends on it).
Last Validation: Simulator build of 1.3.1 (57) on this branch; CI on the release PR.
Last Updated: 2026-12-10

# 1.3.1

Current Phase: 1.3.0 (56) is in App Review. Next build is 1.3.1.
Active Story: Rebrand leftovers on `cursor/1.3.1-rebrand` (PR #320). Step 5 blocking review fix: stored report source stays `RunSmart`; UI uses `displaySourceLabel` / `displayReportTitle`. Activity-row screenshot in `docs/rebrand/screenshots/activity-row-coachrunner.png`.
Next Recommended Story: Merge #313 (M9) then re-merge `origin/main` into #317/#318/#320 (ledger: keep main M9 `20261209155000`); coach demo account for App Review; What's New and review notes once Coach v2 opens to real coaches.
Blockers: Edge functions need a deploy by the founder. Domain switch waits for the lawyer. #317/#318/#320 main merges blocked until #313 lands on main.
Last Validation: `CoachRunnerRebrandTests` + `CoachRunnerRebrandScreenshotTests` on iPhone 17 sim (focused xcodebuild): all passed. Prior full suite: 1860 executed, 1812 passed, 0 failed, 48 skipped. Deno tests 205 passed, 0 failed.

# 2026-12-10: C8.7 Review/Edit/Publish draft PR

Current Phase: Phase 5 coach builder.
Active Story: C8.7 review/edit/publish on `cursor/c8-7-review-publish` (worktree `wt-c87-review-publish`), base `cursor/c8-6-ai-draft` (334762e). Migration M7b `20261209160000_coach_plan_review_publish.sql` written, not applied (clone/update/list + publish push queue + coach_changed). D3–D5 UI replaces the C8.6 placeholder.
Next Recommended Story: Founder review of this draft PR and of M7 (#314); do not apply M7b until M7 is applied. C8.8 athlete published view after merge.
Blockers: M7 and M7b not applied; web mirror not in this PR (do not touch web).
Last Validation: Tier 2 blockers on #318 fixed. Deno coach_notify/ _shared/ 83 passed, 0 failed, type check on. SQL coach_plan_review_publish PASS after consent_v2 prerequisite. CoachPlanDraftTests 34 pass. Full IOS RunSmart appTests 1842 passed, 50 skipped, 0 failed on iPhone 17. Stale publish screenshots regenerated with Load latest. M7b remains written, not applied.
# 2026-12-10: C8.11 assign one workout to several athletes

Current Phase: Phase 5, lane A. C8.11 assign, no migration (uses M8, applied).
Active Story: C8.11 draft PR #317; code-reviewer approved; Cursor review waits on `agent login`.
Next Recommended Story: Founder review and yes on #317; then C8.7 publish after C8.6 lands.
Blockers: Cursor CLI not signed in. Simulator smoke not run (needs a signed-in v2 coach).
Last Validation: 2026-12-10 full suite 1847 passed, 2 failed (both fixed or infra), 49 skipped; affected classes 64/64 after fix.
Last Updated: 2026-12-10

# 2026-12-10: C8.12 Deno blocker fixed

Current Phase: Phase 5. C8.12 club messages on `cursor/c8-12-broadcasts` (worktree `wt-c812-broadcasts`), PR #313.
Active Story: Deno re-review blocker: drop `broadcast_id` from the notify target, and seed `w.store.broadcasts` before the quiet-hours flush.
Next Recommended Story: Founder review of #313. M9 stays written, not applied.
Blockers: M9 not applied.
Last Validation: `deno test coach_notify/ _shared/` 84 passed, 0 failed, type check green.

# 2026-12-10: CoachRunner 1.3.0 (56) archived, upload waits on Xcode sign-in

Current Phase: Phase 5; first release under the CoachRunner name (Apple notice APP289953).
Active Story: Release 1.3.0 (56), PR on release/1.3.0-56; signed IPA ready, TestFlight upload not done.
Next Recommended Story: Founder uploads from Organizer, coach TestFlight pass, then ASC name, listing and Submit for Review.
Blockers: Xcode has no App Store Connect account session for team 8VC4R5M425; founder must sign in and upload.
Last Validation: 1856 tests, 1808 pass, 0 fail, 48 skipped; SE smoke; archive and backend check passed.

Last Updated: 2026-12-10

# 2026-12-10: M8 and M11 applied to production

Current Phase: Phase 5. M8 (templates) and M11 (clubs) applied to production 2026-12-10 on founder yes.
Active Story: Ledger PR for M8 (prod 20261210045330) and M11 (prod 20261210045517).
Next Recommended Story: C8.11 assign UI on M8; web mirrors: Running-coach #217 (M8) and a new M11 mirror.
Blockers: Web repo mirrors not merged. M9 (#313) and M7 (#314) not approved.
Last Validation: Stored SQL md5 equals both files; RLS, search_path, anon grants verified; advisors show no new risk.
Last Updated: 2026-12-10

# 2026-12-09: C8.12 club messages

Current Phase: Phase 5. C8.12 broadcasts, migration M9 written and not applied.
Active Story: Club messages on `cursor/c8-12-broadcasts` (worktree `wt-c812-broadcasts`), draft PR #313. M9 is `20261209155000_coach_broadcasts.sql` (after applied M11). Review blockers fixed; main merged in after M8/M11 apply.
Next Recommended Story: Founder review of #313. **M9 needs founder yes.** Do not apply it.
Blockers: M9 is not applied. Local SQL suite did not run (no Docker or Postgres).
Last Validation: Merged `origin/main` (analytics, ledger, progress). CoachBroadcast + CoachPlanDraft iOS pass; Deno coach_notify + _shared 84 pass. M9 renamed to `20261209155000` so it sorts after merged M7; `check_migrations.py --base origin/main` passes with no exception.

# 2026-12-09: C8.6 AI draft + M7 draft PR

Current Phase: Phase 5 coach builder.
Active Story: C8.6 AI draft plan + M7 on `cursor/c8-6-ai-draft` (worktree `wt-c86-ai-draft`), draft PR #314. M7 is `20261209150000_coach_plan_versions.sql` (M9 is now 155000, after M7). Migration written, not applied. Not merged.
Next Recommended Story: Founder review of #314; M7 needs its own founder yes before any apply. C8.7 publish UI next after M7.
Last Validation: Review blockers fixed (SQL total_weeks/end_date tests; `coach_reserve_ai_draft_attempt` before OpenAI; header after M11/M9). Deno coach_plan_draft 68 pass. SQL suite not re-run here (no Docker). Main merged after M8/M11 production apply.
Last Updated: 2026-12-10

# 2026-12-09: 1.2.8 (55) uploaded to TestFlight

Current Phase: Phase 4 shipping on 1.2.8 (55); phase 5 next.
Active Story: Build 55 uploaded to TestFlight with the duplicate-save fix.
Next Recommended Story: Phase 5 C8.9 builder, per docs/plans phase 5 plan (#296).
Blockers: None.
Last Validation: Archive 1.2.8 (55), release backend check passed, upload succeeded 2026-12-09.
Last Updated: 2026-12-09


# 2026-12-09: C8.14 clubs and Plan Mode

Current Phase: Phase 5. C8.3, C8.9, C8.10, C8.14 and the CoachRunner rename merged 2026-12-09.
Active Story: Apply M8 (templates), then M11 (clubs, renamed to 20261209140000); review Cursor #313 (C8.12, M9) and #314 (C8.6, M7).
Next Recommended Story: Merge #307, TestFlight build with CoachRunner name; then C8.11 assign.
Blockers: M8 and M11 not applied; each needs a founder yes. App Store Connect name change is a founder step.
Last Validation: 2026-12-09 CI green on #310 after merging main with M8; all Supabase migration jobs passed, iOS build and unit tests passed.
Last Updated: 2026-12-09

# 2026-12-09: C8.10 templates and M8 written (draft PR)

Current Phase: Phase 5, lane A (Claude Code): C8.3, then C8.10 and C8.11.
Active Story: C8.10 templates; M8 written, not applied; draft PR #312, main merged in after C8.3 #309 landed.
Next Recommended Story: Founder yes to apply M8; then C8.11 assign.
Blockers: M8 needs its own founder yes.
Last Validation: M8 hardened per Cursor review (66cc52a): SQL suite PASS locally; web mirror #217 updated.
Last Updated: 2026-12-09

# 2026-12-09: Rename RunSmart to CoachRunner (Apple notice APP289953)

Current Phase: Phase 5 builder lanes plus the CoachRunner rename (rollout step 5), forced by the Apple trademark notice.
Active Story: Rename RunSmart to CoachRunner, PR #311; CR icon, launch mark and in-app mark in; ready for review.
Next Recommended Story: Merge #311, TestFlight build with the rename, App Store Connect name change.
Blockers: None in code. App Store Connect name and listing are founder steps.
Last Validation: Full unit suite on iPhone 17 sim: 1740 pass after test fixes, 0 fail, 43 skipped.
Last Updated: 2026-12-09

# 2026-12-09: C8.9 four-week coach calendar

Current Phase: Phase 5 coach builder.
Active Story: C8.9 four-week calendar, PR #308. Claude Code took over from Codex; review fixes in, CI rerunning.
Next Recommended Story: C8.6 after C8.3 is merged on main.
Last Validation: CoachAthleteDetailTests 19 pass incl. 3 new drop-guard tests; calendar shots regenerated; iPhone 17 sim.
Last Updated: 2026-12-09

# 2026-12-09: Build 54 device QA checks 0–9 completed

Current Phase: Phase 4 TestFlight re-test on 1.2.8 (54).
Active Story: C8.9 four-week calendar, PR #308. Claude Code took over from Codex; review fixes in, CI rerunning.
Next Recommended Story: Merge the duplicate-save fix, ship phase 4 build, then start phase 5 with C8.9.
Blockers: None.
Last Validation: AddSheetTests 17/17 pass on iPhone 17 Pro sim, including 2 new duplicate-save tests.

Current Phase: Phase 5, lane A (Claude Code): C8.3, then C8.10 and C8.11.
Active Story: C8.3 structured steps and repeats; PR #309, two Codex P2 findings fixed, CI rerunning.
Next Recommended Story: C8.10 templates (needs M8 founder yes); C8.6 can start for Codex once C8.3 merges.
Blockers: None for C8.3. M8 migration needs a separate founder yes.
Last Validation: 108 coach workout tests pass (steps, edit, service, add sheet) after Codex fixes; iPhone 17 sim.
Last Updated: 2026-12-09

# 2026-12-09: Build 54 athlete sign-in still fails in XCUITest

Current Phase: Phase 5, lane A (Claude Code): C8.3, then C8.10 and C8.11.
Active Story: Re-run after password reset; stopped at athlete sign-in.
Next Recommended Story: Manually sign in as +athletenoplan on iPhone 13 to confirm password, then re-run XCUITest (keep iPhone Mirroring quit).
Blockers: Automation stays on Sign in sheet after submit; then kAXErrorServerNotFound.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-09

# 2026-12-09: Build 54 USB UITest retry still Blocked

Current Phase: Phase 4 TestFlight re-test on 1.2.8 (54).
Active Story: iPhone 13 USB re-run of checks 1–8; UITest init still fails.
Next Recommended Story: Unlock iPhone 13, turn on Settings > Developer > Enable UI Automation, unlock once, re-run XCUITest.
Blockers: sharing.authentication Code=12 Timed out waiting for response; device Locked so Enable UI Automation could not be verified.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-09

# 2026-12-09: Build 54 one-phone QA attempt (iPhone 13)

Current Phase: Phase 4 TestFlight re-test on 1.2.8 (54).
Active Story: Device QA report for checks 0–9 on iPhone 13 only.
Next Recommended Story: Re-run XCUITest checks 1–8 once the iPhone 13 is on USB (or UI-testing pairing works over the network); then founder can clear Blocked rows.
Blockers: XCUITest SFAuthentication over localNetwork — no USB; iPhone 17 and iPhone (77) excluded by instruction.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-09

# 2026-12-09: Build 54 test accounts ready

Current Phase: Founder device re-test of TestFlight 1.2.8 (54).
Active Story: Fixtures ready; fresh coach skipped (sign-in fails); no-plan athlete linked to blank-name coach by SQL. BUILD-54-QA-REPORT started.
Next Recommended Story: Founder runs TEST-PASS.md on build 54; Claude fills BUILD-54-QA-REPORT.md from the results.
Blockers: Founder device pass. Web 211 waits for founder merge decision.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-09

# 2026-12-08: 1.2.8 (54) uploaded; #297 applied

Current Phase: Founder device re-test of TestFlight 1.2.8 (54).
Active Story: #301 merged (`a501afb`). Production apply of `20261207120000_athlete_add_own_workout.sql` done (function exists; ledger `20261207120000`). Archive from `a501afb`, live backend gate passed, ASC upload succeeded (build 54 processing). Ledger docs on `cursor/ledger-297-applied` (`182a0f2`); Codex to open/merge that PR.
Next Recommended Story: Founder installs 54 on both phones and runs docs/qa/phase4/TEST-PASS.md (skip §6 Garmin). Use docs/qa/phase4/BUILD-54-FIXTURES.md.
Blockers: None for upload. Wait for ASC processing, then Update in TestFlight.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-08

# 2026-12-08: Release 1.2.8 (54) cut

Current Phase: Cut build 54 from origin/main after #300; apply #297 SQL before archive/upload.
Active Story: CURRENT_PROJECT_VERSION 53 to 54 only. Docs: corrected BUILD-53-QA-REPORT, 1.2.8 release notes for 54 (#297 app, #299, #300), BUILD-54-FIXTURES (no Garmin), TEST-PASS section 6 deferred.
Next Recommended Story: Push/PR/CI/merge, then production apply of 20261207120000_athlete_add_own_workout.sql, then archive/upload 54, then founder device re-test.
Last Updated: 2026-12-08

# 2026-12-08: Phase 4 general Add and blank coach name fixes

General Add now initializes its sheet model on presentation. Today and Plan reuse the plan generation fallback for blank coach names.
Validation on the iPhone 17 simulator: both new tests reproduced the issues on the base, then all 57 focused tests passed. Walked Add from athlete Plan, coach My plan, and a coach's athlete page, and checked the blank-name labels on Today and Plan. Coach and linked-athlete scenarios used local fixtures.
Build remains 1.2.8 (53).

# 2026-12-07: Garmin pause record refreshed for PR #291

Current Phase: Record the existing production pause in source control.
Active Story: Merged main into PR #291; kept earlier log entries. Live read-only verification found the migration history version and no garmin-worker-drain job.
Next Recommended Story: Merge the record when GitHub checks pass and all review threads are resolved.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-07

# 2026-12-06: #243 Garmin worker record migration, main merged in

Current Phase: Garmin fixes before the Supabase key swap; #243 conflicts resolved on cursor/garmin-worker-243.
Active Story: Merged origin/main (only tasks/progress.md conflicted). Migration CI failed: the 2026-11-22 file is older than main's newest, so it is listed in BACKFILLED_APPLIED like the 2026-11-20 backfill, with a ledger row.
Next Recommended Story: Founder yes to merge. Web mirror #174 needs the same ledger row (identical copy rule).
Blockers: Founder decision. Supabase key swap waits for web #191. `supabase migration repair` for this version is Nadav's call.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-06

# 2026-12-02: Garmin worker pause migration is now a record (draft PR #243)

Current Phase: pause live in production since 2026-12-01 ~16:15 Israel time (manual cron.unschedule); file kept as record.
Active Story: migration guards pg_cron with to_regclass; byte-identical with web #174.
Next Recommended Story: web #191 auth fix, then new Run-Smart secret key in Vercel running-coach.
Blockers: Do not apply; prod already unscheduled. Key fix waits for #191.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-02

# 2026-11-22: Garmin worker 500 report (draft PR #243)

Current Phase: report only; garmin-worker-drain fails with Unregistered API key from running-coach.
Active Story: founder picks fix (new Run-Smart secret key in Vercel) or fallback pause migration.
Next Recommended Story: Garmin credential rotation per docs/runbooks/2026-11-22-garmin-worker-500.md.
Blockers: founder action in Supabase and Vercel; no production change made.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-22

# 2026-12-07: #297 Codex Tier 2 fix (past day refused), updated from main after #299

Current Phase: Follow-up to P4.6, PR #297 (athlete_add_own_workout RPC). Not part of phase 4.
Active Story: Codex Tier 2 P2 on 4bb1654: the RPC accepted a past date and could insert a workout or fill an unlocked rest row in the past. It now raises workout_not_editable (P0001) for p_date before coach_athlete_today (notification time zone, then the plan's created_in_timezone, then UTC), the same rule as coach_create_workout. The client already maps any RPC error to .failed, so no Swift change. SQL test: past rest row and past empty day raise and write nothing; today saves. Ledger row: past-day rule added and "Mirrored in Running-coach #209"; web #209 re-mirrored byte-identical. Merged origin/main (a7872f4, #299); only tasks/progress.md conflicted, kept main and prepended the #297 entries.
Next Recommended Story: CI green, then Codex re-review. Do not merge or apply without founder yes.
Blockers: Migration not applied. SQL suites not run locally (no Docker daemon); CI runs them.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-07

# 2026-12-07: #297 race test gate, updated from main after #298

Current Phase: Follow-up to P4.6, PR #297 (athlete_add_own_workout RPC). Not part of phase 4.
Active Story: CodeRabbit round 3: athlete_add_own_workout_race.sh drops the fixed sleeps. Each holder takes its lock and waits on an advisory gate (race_gate) before commit; the contender starts only after the holder is seen at the gate, and the gate opens only after the contender state is seen. Merged origin/main (ce716d4, #298 release merged); only tasks/progress.md conflicted, kept main and prepended the #297 entries.
Next Recommended Story: CI green. Founder: ledger row still reads "Not mirrored to the web repo" while the web twin is Running-coach- #209 (both ledgers must change together). Do not merge or apply without founder yes.
Blockers: Migration not applied. SQL suites not run locally (no Docker daemon); CI runs them.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-07

# 2026-12-07: #297 CodeRabbit round 2 fixes

Current Phase: Follow-up to P4.6, PR #297 (athlete_add_own_workout RPC). Not part of phase 4.
Active Story: The rest-row lookup takes FOR UPDATE SKIP LOCKED, so the add never waits for a row lock while holding the plan-day key 61 (two adds and two coach moves on swapped days could deadlock); a rest row another writer holds reads as date_taken. Race test case 4 proves it (lock_timeout 1s, then the fill succeeds once free). SQL suite row checks use IS DISTINCT FROM so a null field cannot pass silently.
Next Recommended Story: CI green. Founder: web-repo twin of the migration (ledger thread left open), apply on its own yes. Do not merge or apply without founder yes.
Blockers: Migration not applied. SQL suites not run locally (no Docker daemon); CI runs them.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-07

# 2026-12-07: #297 updated from main after #294 merged

Current Phase: Follow-up to P4.6, PR #297 (athlete_add_own_workout RPC). Not part of phase 4.
Active Story: Merged origin/main (e7203e2, #294 merged) into cursor/athlete-add-own-workout-rpc. No conflicts. The PR diff vs main is now only the RPC work: migration, rollback, SQL suite and race test, pr-checks.yml matrix rows, TrainingPlanRepository RPC call with PGRST202 fallback, AddSheetTests, docs (rollback, writers, migration ledger).
Next Recommended Story: CI green including Supabase migrations. Founder decides the two open threads (web-repo twin of the migration; #294 run-log draft note, now merged code). Do not merge or apply without founder yes.
Blockers: None new. Migration not applied.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-07

# 2026-12-07: Atomic own-workout add, athlete_add_own_workout RPC (not phase 4)

Current Phase: Follow-up to P4.6 (#294 CodeRabbit major), branch cursor/athlete-add-own-workout-rpc stacked on cursor/p4-6-add-sheet. Not part of phase 4; does not block the test pass.
Active Story: Migration 20261207120000_athlete_add_own_workout.sql: one security definer function that locks the plan FOR SHARE, takes the coach plan-day advisory lock (key 61, as coach_create_workout), re-reads the day and inserts, fills the single unlocked rest row (old duration, pace, structure, intensity cleared) or answers date_taken. Statuses saved / date_taken / no_plan / not_owner. Rollback file, SQL suite and a two-connection race test against coach_create_workout, both in the CI db matrix. The app calls the RPC first and falls back to the P4.6 client path on PGRST202.
Next Recommended Story: PR #297. CodeRabbit fixes done: null-safe owner check (a legacy plan with a null auth_user_id and another user's profile_id is not_owner), a completed rest row is never filled (RPC, client fallback and ownWorkoutSlot), the fill re-checks plan and day. Left for the founder: the web-repo twin PR for the migration; the #294 run-log draft note surfaced on #297. Merge after #294. Apply order: Batch C (applied 2026-12-02), then this file, each on its own founder yes. Not applied.
Blockers: Batch C is live in production since 2026-12-02 and C8.2 is in build 52, so the coach and runner same-day race in #294 exists today for a v2 pair; this RPC closes it once applied. The runner's own other writers (second device, web sync, suggested workout) do not take key 61 and still race the insert. SQL suites not run locally (no Docker daemon); CI runs them.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-07

# 2026-12-07: P4.6 Log a run, an edit during save stays unsaved

Current Phase: Phase 4 follow-up, branch cursor/p4-6-runlog-draft-fix from main ce716d4 (#298 merged).
Active Story: CodeRabbit minor from #297 (thread on SecondaryFlowView.swift): fields stayed editable while saveManualRun ran, then savedRun was set on the edited draft, so Cancel dropped the newer input without asking. AddRunLogDraft now counts edits; finishSave shows the confirmation only if no edit happened during the save.
Next Recommended Story: Founder yes to merge. Not in build 53.
Blockers: Founder decision.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-07

# 2026-12-07: Release RunSmart 1.2.8 (53): phase 4 + HealthKit background import

Current Phase: Release prep, branch cursor/release-phase4 from main da6ad88 (#293, #294, #274 merged with founder yes).
Active Story: MARKETING_VERSION 1.2.7 to 1.2.8 and CURRENT_PROJECT_VERSION 52 to 53 in all six build configurations. Release notes in docs/qa/releases/1.2.8/README.md: phase 4 P4.1 to P4.6 (#287, #288, #289, #290, #292, #294) and HealthKit background import (#293). Test script: docs/qa/phase4/TEST-PASS.md.
Next Recommended Story: Founder yes to merge and upload build 53, then run docs/qa/phase4/TEST-PASS.md on both phones. Follow-up PR for the P4.6 Log a run draft-saved race (CodeRabbit minor, see the 1.2.8 README).
Blockers: Not archived, not uploaded. Upload waits for founder yes. #297 (own-workout RPC) is not in this release; its migration is not applied.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-07

# 2026-12-07: #274 updated from main after #293 and #294 merged

Current Phase: Phase 4 docs, PR #274 (PRODUCT.md).
Active Story: Merged origin/main (e7203e2, #294 P4.6 Add sheet) into the PR branch. Only tasks/progress.md conflicted: kept main's file and prepended the #274 entry missing on main. No code in this PR.
Next Recommended Story: CI green on the new head, then merge #274 (founder approved).
Blockers: None.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-07

# 2026-12-06: PRODUCT.md current problems match main (#274)

Current Phase: Phase 4; P4.3 merged (912d5a7), P4.4 merged (#290, 65fd4e4). PRODUCT.md is docs only, to merge together with P4.6.
Active Story: Rewrote the "current app's own problems" line: dropped what main fixed (run card leads Today with its Start action; AI Coach line sits inside it), kept the rest with "still open on main 2026-12-06". Marked #274 ready for review.
Next Recommended Story: Founder yes to merge #274 together with P4.6.
Blockers: Founder must type "yes" before merging.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-07

# 2026-12-07: #294 updated from main after #293 merged

Current Phase: Phase 4, story P4.6, PR #294.
Active Story: Merged origin/main (039b10d, #293 HealthKit background import) into cursor/p4-6-add-sheet. Only tasks/progress.md conflicted: kept main's file and prepended the P4.6 entries missing on main. No code conflicts.
Next Recommended Story: CI green on the new head, then merge #294 (founder approved), then #274.
Blockers: None.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-07

# 2026-12-07: P4.6 review fixes (#294)

Current Phase: Phase 4, story P4.6, PR #294.
Active Story: Fixed 7 of 8 review threads. A rest-day fill updates only while the row is still rest, returns the row, and reports day taken unless the new type landed (a coach lock keeps the old fields without an error). The fill writes null over the old duration, pace, structure and intensity (Flex Week rest days). Log a run keeps its fields across mode switches (AddRunLogDraft held by AddSheetModel). Closing checks every retained draft: run log, own plan, athlete plan. General Add gets Cancel and the same "Discard changes?" guard as the athlete-page sheet.
Next Recommended Story: Founder decision on the remaining major thread: an atomic own insert needs a migration (RPC sharing the coach plan-day lock, key 61). Then founder yes to merge with #274.
Blockers: The day check and insert are not atomic against a coach adding a workout the same moment. Correct fix needs a migration; waiting for founder yes on the plan.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-07

# 2026-12-07: P4.6 Add sheet

Current Phase: Phase 4, story P4.6, branch cursor/p4-6-add-sheet from main after #292 merged (4f5eac5).
Active Story: P4.6 one "Add" sheet: Log a run or Plan a workout. Plan a workout writes to the runner's own active plan (no migration): an empty day gets a new row, a single unlocked rest day is filled, any other day is refused. From an athlete's page, For = Me or that athlete (the athlete path reuses the tested coach save). From the general Add, a coach sees Me only plus "To plan for an athlete, open their page." (founder picked athlete_page scope 2026-12-07).
Next Recommended Story: CodeRabbit review, then founder yes to merge together with #274. Then the single test pass (TestFlight smoke test, Coach Today with a coach account, GARMIN_CONNECT_ENABLED on and Garmin connect).
Blockers: parkrun cannot be a planned workout: workouts.type check has no parkrun, so it is kept in Log a run only; planning parkrun needs a migration. AX5: the segmented pickers do not grow with Dynamic Type (system control).
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-07

# 2026-12-07: #293 HealthKit background review fixes

Current Phase: Stage 2 HealthKit background delivery, PR #293 (branch cursor/healthkit-bg-268).
Active Story: Fixed all review threads. Stored upload retries are bound to the account that staged them (healthUploadOwnerID); signed out or another account takes none. Failed plan lookups are reread by Health id on manual sync at any age, for their account only (newest 20). Disconnect bumps a connection generation, so an import already running stops writing, uploading and saving status. Background registration follows the runner's own Connect or Disconnect choice, not the last saved status. A manual tap queued during an import keeps manual semantics on the follow-up read. Deleted-workout hides refresh benchmark stats. Device checklist: background instead of force-quit, event order, deleted_count only for a background wake.
Next Recommended Story: Founder yes to merge. Then close #268 with a link.
Blockers: Founder yes. Device checks need a real iPhone (docs/qa/healthkit-background-delivery-device-checklist.md).
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-07

# 2026-12-06: #293 Codex review fixes (HealthKit background import)

Current Phase: Stage 2 HealthKit background import, PR #293 (supersedes #268); main merged in.
Active Story: Codex P1: runs saved on the phone that still wait for upload or plan completion now join every import (the anchor had moved past them, so they could be stranded). Codex P2: a Health wake during an import now triggers one more read when it finishes (HealthSyncGate follow-up); the delivery class no longer drops such wakes.
Next Recommended Story: CI, CodeRabbit (rate-limited on first ask), founder yes to merge, then close #268.
Blockers: Founder must type "yes". Real background delivery needs a device (single test pass after P4.6).
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-06

# 2026-12-06: Stage 2 HealthKit background import (supersedes #268)

Current Phase: Stage 2 HealthKit background import; branch cursor/healthkit-bg-268 (main merged in, no rebase).
Active Story: Review fixes: a background wake while signed out imports nothing (nil == nil passed the account check); one Health import at a time across manual and background (HealthSyncGate), which also stops two imports racing on the anchor; corrected the timeout comment (sync is not cancelled).
Next Recommended Story: Founder yes to merge.
Blockers: Founder must type "yes" before merging. Background delivery stays registered after sign-out; it now does nothing until someone signs in. Background delivery needs a device to verify (single test pass after P4.6).
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-06

# 2026-12-02: #268 review fix, HealthKit import rechecks the account before local writes

Current Phase: Stage 2 (HealthKit background import); iOS #268 draft, review P1 fixed.
Active Story: Import rechecks the signed-in account after each await, before snapshot, staging, hiding deletions and anchor save.
Next Recommended Story: Founder device pass (checklist rows 1-10), then both model reviews on #266 and #268.
Blockers: Background Delivery must be on in the developer portal; signed-device test not run.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-02

# 2026-11-29: Stage 2, HealthKit background import (Phase 1b)

Current Phase: Analytics program Stage 2; draft PR open; needs App ID background-delivery capability and device test.
Active Story: Observer + background delivery at launch, anchored import with per-account anchor, deleted workouts hidden, source_app classifier (local + analytics).
Next Recommended Story: Stage 3: training analytics spec (docs PR in web repo).
Blockers: Nadav enables HealthKit Background Delivery on App ID com.runsmart.lite; device checklist in docs/qa. No schema change.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-29

# 2026-12-06: P4.5 Empty and error states

Current Phase: Phase 4, story P4.5, branch cursor/p4-5-empty-states, retargeted to main after #290 merged; main merged in.
Active Story: P4.5 coached runner with no plan sees "Build your plan" naming the coach (founder picked the mode-based copy 2026-12-06); Coach Today with 0 athletes says "No athletes yet" once; renders for no athletes, loading, error, offline, athlete no plan, coached no plan.
Next Recommended Story: Founder yes on #292. Then P4.6 Add sheet. CodeRabbit fix: a blank coach name reads "Your coach".
Blockers: Group mode "Use {Coach}'s plan" needs a migration (coach_group_plans is readable by its coach only; athletes see the settings only through lookup_invite with a code), so group mode shows the individual copy for now. No draft or publish exists yet (C8.7), so "offline: publish waits" has nothing to gate.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-06

# 2026-12-06: P4.4 Athlete page and day

Current Phase: Phase 4 (coach screens for a coach who also runs), story P4.4, PR into main from cursor/p4-4-athlete-page. P4.3 merged as 912d5a7.
Active Story: P4.4 week cells name the workout, "+ Add" on empty days from today opens the editor, pain flag card on top with Reply (no chips) and the doctor or physio line, name once (nav title only), one Planned card with the state once and time first, runs under 60 s shown as Not counted and never paired.
Next Recommended Story: CodeRabbit review, then founder yes to merge. P4.5 empty states may start stacked on this branch.
Blockers: Founder must type "yes" before merging. Open question: roster and Coach Today counts (CoachAthleteRow.make) still count a sub-60 s run; changing them is a 4th unexpected file. Device, TestFlight, coach-account and Garmin tests wait for one full pass after P4.6.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-06

# 2026-12-06: P4.3 Plan: My plan and Athletes

Current Phase: Phase 4 (coach screens for a coach who also runs), story P4.3, PR #289 into main.
Active Story: P4.3 Athletes list as group cards, title Athletes, count on the pill; open athlete kept across My plan. Rebased onto main after #288. Review fixes: hide false "Athletes · 0", hold restored path until Plan Mode loads, reset shared path on owner change, roster rows read-only while Plan Mode failed to load.
Next Recommended Story: Founder yes to merge this head. Then P4.4 Athlete page and day.
Blockers: Founder must type "yes" before merging. Device, TestFlight, coach-account and Garmin tests wait for one full pass after P4.6.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-06

# 2026-12-06: P4.2 Coach Today

Current Phase: Phase 4, coach screens for a coach who also runs.
Active Story: P4.2, PR #288 into main. Coach Today opens on Today, followed by the coach's own run. Setup lives in Profile. Addressed CodeRabbit reports on cold-launch push routing, partial run-data failures, group-plan delete scope, and the checklist base. Pushes and cached roster rows use the same navigation guard while plan setup is unresolved.
Next Recommended Story: Merge PR #288 after green CI, current-head review, and founder approval. Then rebase PR #289 onto main and retarget it.
Blockers: Current-head CI and review pending. Founder must type "yes" before merging. Device, TestFlight, coach-account, and Garmin checks are scheduled together after P4.6.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-06

# 2026-12-06: P4.1 Codex review fixes (#287)

Current Phase: Phase 4 (coach screens for a coach who also runs), story P4.1 coach tabs, PR 287 waiting for merge yes.
Active Story: P4.1 Codex fixes: coach notification prompt on Plan > Athletes; pushed athlete waits for the plan lookup.
Next Recommended Story: Merge 287, then merge main into P4.2 (PR 288), carry the prompt fix to Today, retarget 288 to main.
Blockers: Founder yes needed to merge 287.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-06

# 2026-12-04: Release hand test fixes (round 1)

Current Phase: Phase 4 (coach screens for a coach who also runs), story P4.1 coach tabs.
Active Story: P4.1: five tabs for everyone; Athletes replaces Plan for a coach with no plan; My plan/Athletes segments otherwise.
Next Recommended Story: P4.2 Coach Today: athletes first (Needs you today, Check in, On track), then the coach's own run.
Blockers: None. Plan-setup move to Profile deferred from P4.1 to P4.2 (it still sits on the Athletes screen).
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-06

# 2026-12-04: Light launch splash

Current Phase: Release branch redesign/coachrunner-v1 holds redesign steps 0-3 and Coach v2; splash goes light in a PR.
Active Story: Launch screen and in-app splash: cream background, berry RS mark. App icon unchanged until the rename.
Next Recommended Story: One Codex hand test on both iPhones from the release branch, then TestFlight.
Blockers: Codex out of credits for the phone test.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-04

# 2026-12-04: Redesign step 3 review fixes (#281)

Current Phase: Release branch redesign/coachrunner-v1 holds redesign steps 0-3 and Coach v2 C8.2, C8.4, C8.15.
Active Story: Fixed the clipped toolbar Cancel (fixed 44 pt frame on iOS 26 glass buttons) and mid-sentence "Your coach".
Next Recommended Story: One Codex hand test on both iPhones from the release branch, then TestFlight.
Blockers: Codex out of credits; launch splash still shows the old dark lime logo.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-04

# 2026-12-04: Redesign step 3, coach screens restyle (look only)

Current Phase: CoachRunner light redesign, step 3 of 6, draft PR into redesign/coachrunner-v1; main untouched.
Active Story: Coach tab, athlete and day detail, editor, day picker, toasts, lock tags, C8.15 confirm in light tokens with Dynamic Type.
Next Recommended Story: One Codex hand test on both iPhones, then internal TestFlight of redesign/coachrunner-v1.
Blockers: Codex out of credits for the phone test; coach tab header and invite need a signed-in coach on device.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-04

# 2026-12-04: Integration, redesign steps 0-2 plus Coach v2 C8.2, C8.4, C8.15 on redesign/coachrunner-v1

Current Phase: One release branch redesign/coachrunner-v1 holds redesign steps 0-2 and the coach batch; main untouched.
Active Story: Redesign step 3, coach screens restyle (Coach tab, athlete detail, day detail, workout editor, toasts).
Next Recommended Story: Simulator screenshot pass of athlete and coach screens, then one Codex hand test on both iPhones.
Blockers: Codex out of credits for the phone test; C7.9 (#272) still waits for digest deploys.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-04

# 2026-12-04: Redesign step 2, Codex review fixes (#279)

Current Phase: CoachRunner light redesign, step 2 of 6 in draft PR #279, stacked on step 1 (#278).
Active Story: Week strip reaches every workout on a day (badge plus menu); workout detail text scales with Dynamic Type.
Next Recommended Story: Founder hand test on both iPhones, including the two-workout week strip menu.
Blockers: Demo app hung on the launch splash in the simulator; screenshots rendered by test instead.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-04

# 2026-12-04: Redesign step 1, Codex review fixes (#278)

Current Phase: CoachRunner light redesign, step 1 of 6 in draft PR #278 stacked on #277; shared branch redesign/coachrunner-v1.
Active Story: Codex fixes: Night spinner on pale fills, cream benchmark chip, dark share sheet, tab labels scale to AX1 plus large content viewer.
Next Recommended Story: Merge step 1 into #279 and fix its two Codex P2s (week strip, workout detail text).
Blockers: None for step 1; founder hand test on both iPhones still pending.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-04

# 2026-12-03: Redesign step 2, core screens restyle (look only)

Current Phase: CoachRunner light redesign, step 2 of 6, stacked on step 1 (#278); shared branch redesign/coachrunner-v1.
Active Story: Today, Plan, Workout restyled; post-run effort keys, Report and post-run numbers in Night, sign-in secondary button, no fake bell dot.
Next Recommended Story: Full unit test run, Dynamic Type pass, draft PR into redesign/step1-foundation.
Blockers: No demo switch for a coach-linked athlete; blue-pin variants need the founder hand test.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-03

# 2026-12-03: Redesign step 1, foundation (light theme)

Current Phase: CoachRunner light redesign, step 1 of 6 in draft PR stacked on #277; shared branch redesign/coachrunner-v1.
Active Story: Light tokens, components, type, floating tab bar; 22 dark locks now light; 142 white/black lines fixed in 45 files.
Next Recommended Story: Founder hand test on both iPhones; then step 2 once core boards are final.
Blockers: iOS 26.3 simulator runtime not installed; tint-as-text contrast (green, blue numbers) left for step 2.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-04

# 2026-12-03: Redesign step 0, freeze (docs only)

Current Phase: CoachRunner light redesign, step 0 of 6; shared branch redesign/coachrunner-v1 cut from main 468da58.
Active Story: DESIGN.md tokens mapped to Swift names; rollout plan maps 69 boards; draft PR into redesign/coachrunner-v1.
Next Recommended Story: Step 1 foundation: palette swap, remove 11 live dark locks, fix 203 white/black, type, tab bar. Coach edits stay direct save.
Blockers: Founder OK on step 0; font choice (SF Pro vs rounded); destructive button style; share poster look.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-03

# 2026-12-02: Coach v2 Batch C applied to production (M6a, M6b)

Current Phase: Coach Experience v2 R3; Batch C applied 15:08-15:10 Israel time; digest function not deployed, no digest cron.
Active Story: Batch C apply verified: columns, triggers, RLS, grants, 23 function bodies match files; 0 locked rows.
Next Recommended Story: Founder yes for #264 deploy, Vault URL and cron; then C7.9, C8.15, AC9 check, C8.2.
Blockers: Build 51 app smoke after Batch C not run; #264 needs its own yes.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-02

# 2026-12-01: Coach v2 production apply plan (Batch C and #264), docs only

Current Phase: Coach Experience v2 R3; Batch C not applied, digest function not deployed, no digest cron (checked 16:21 Israel time).
Active Story: Apply plan docs/plans/2026-12-01-coach-v2-apply-plan.md in draft PR #271; nothing applied or deployed.
Next Recommended Story: Founder yes for M6a, M6b, then #264 deploy and cron; then C7.9, C8.15, AC9 check, C8.2.
Blockers: 2026-12-02 apply attempt stopped by deploy-guard: the founder's yes must be typed in this session, not relayed.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-02

# 2026-11-30: Stage 4 iOS debrief, only metrics that exist

Current Phase: Analytics program Stage 4; debrief PR stacked on core #269; edge function change written, not deployed.
Active Story: RunDebriefMetrics to on-device debrief; cloud gets metrics only after consent (flag off); prompt rule + sanitizer + eval cases.
Next Recommended Story: Stage 5 strength and mobility in the plan.
Blockers: Nadav: consent decision before metrics go to cloud; deploying coach_message is Nadav's; run prompt_eval_live.ts first.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-02

# 2026-11-30: Stage 4 iOS core, honest training load (slice 1)

Current Phase: Analytics program Stage 4; iOS core PR open; debrief PR stacked next; web #200.
Active Story: Run load (pace > HR > effort > none), thresholds entered or estimated, EWMA base/recent, shared vectors with web, neutral status words.
Next Recommended Story: Stage 4 iOS debrief metrics + prompt rule (stacked), then Stage 5 strength and mobility.
Blockers: None for code. Per-run load upload needs a consent yes and the migration freeze to lift.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-02

# 2026-11-29: Stage 1.5 iOS, no invented readiness or zone numbers

Current Phase: Analytics program Stage 1.5 (honest numbers); iOS PR open with web #198.
Active Story: Zone analysis empty state; readiness only from body battery or Health sleep/HRV/resting HR, else 0 ("--"); no Health "body battery".
Next Recommended Story: Stage 2: HealthKit background import (Phase 1b).
Blockers: None. No migration. Personal zones and baselines wait for Stage 3/4.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-12-01

# 2026-11-27: C8.5 AI and athlete side respect coach locks (lane A)

Current Phase: Coach Experience v2 R3 (coach builds workouts); C8.5 PR open, no migration, Batch C still not applied.
Active Story: C8.5: locked ids in AI context, flex week lock filter (server and client), hidden actions, lock copy, P5 block, G21 line.
Next Recommended Story: C7.9 counted goal-change warning on the persistGeneratedPlan acknowledgedReplacedCount seam; then C8.15.
Blockers: AC 9 device check (1.2.6 against Batch C schema) not run; expected behavior documented as unverified.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.

# 2026-11-27: C8.16 bundled athlete plan-update push (athlete_plan_update_digest)

Current Phase: Coach Experience v2 R3 (coach builds workouts); C8.16 PR open, function written, not deployed, no cron.
Active Story: C8.16 athlete_plan_update_digest: one push per coach-change batch, 10 quiet minutes, compare-and-set claim on the queue.
Next Recommended Story: C8.2 (needs C8.5); C8.7 publish RPC must delete the athlete_plan_update_queue row (AC2).
Blockers: Needs Batch C (M6a) applied, then Nadav deploys the function and creates the 2-minute cron.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-27

# 2026-11-27: C8.1b coach plan locks written (M6b, stacked on C8.1a)

Current Phase: Coach Experience v2 R3 (coach builds workouts); C8.1b PR open stacked on C8.1a, M6b written and not applied.
Active Story: C8.1b M6b 20261127110000_coach_plan_locks.sql: plans trigger, athlete RPCs, lock release at link end and account deletion.
Next Recommended Story: C8.5 (AI and athlete side respect coach locks) after Batch C review; retarget C8.1b PR to main once #262 merges.
Blockers: None. Batch C (M6a then M6b) applies only after a read-only audit, on Nadav's yes.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-27

# 2026-11-27: C8.1a second-model review fixes (coach_id indexes, update defaults, bash suites in CI)

Current Phase: Coach Experience v2 R3 (coach builds workouts); C8.1a PR open, migration written and not applied.
Active Story: C8.1a M6a: coach_id partial indexes, coach_update_workout planned fields required, race and release tests in CI.
Next Recommended Story: C8.1b rebases; coach_update_workout callers must pass duration, pace, notes, structure explicitly.
Blockers: None. Batch C applies M6a with M6b after a read-only audit, on Nadav's yes.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-27

# 2026-11-27: C8.1a second Codex review fixes (auth lock 0, unlock-script order and owner)

Current Phase: Coach Experience v2 R3 (coach builds workouts); C8.1a PR open, migration written and not applied.
Active Story: C8.1a M6a: gate takes auth.users KEY SHARE first; unlock script locks plans first, resolves owner via plan.
Next Recommended Story: C8.1b (M6b) rebases on this head; end_coach_link follows lock order auth, link, plan, workout, advisory.
Blockers: None. Batch C applies M6a with M6b after a read-only audit, on Nadav's yes.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-27

# 2026-11-27: C8.1a Codex review fixes (link and plan locks, id, unlock filter)

Current Phase: Coach Experience v2 R3 (coach builds workouts); C8.1a PR open, migration written and not applied.
Active Story: C8.1a M6a Codex fixes: lock order link, plan, workout, advisory; locked id kept; single-athlete unlock filter.
Next Recommended Story: C8.1b (M6b) rebases on this head; end_coach_link must follow the documented lock order.
Blockers: None. Batch C applies M6a with M6b after a read-only audit, on Nadav's yes.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-27

# 2026-11-27: C8.1a coach workout locks written (M6a, commit 4b53a35)

Current Phase: Coach Experience v2 R3 (coach builds workouts); C8.1a PR open, migration written and not applied.
Active Story: C8.1a M6a 20261127100000_coach_workout_locks.sql; PR review and web mirror PR pending founder yes.
Next Recommended Story: C8.1b (M6b plan trigger, athlete RPCs, lock release); M6b needs a timestamp at most 24h ahead.
Blockers: None. Batch C applies M6a with M6b after a read-only audit, on Nadav's yes.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-27

# 2026-11-26: TF-1b kill-switch drill passed

Current Phase: Coach Experience v2 TF-1 complete on build 51: push delivery and kill-switch drill passed.
Active Story: None; drill times recorded in docs/coach-v2-rollback.md section 4.
Next Recommended Story: Founder picks the next Coach v2 step (pilot coach allowlist or remaining build plan stories).
Blockers: None.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-26

# 2026-11-26: Build 51 push delivery verified on both phones

Current Phase: Coach Experience v2 TF-1b; push delivery passed on build 51, kill-switch drill next.
Active Story: TF-1 kill-switch drill (runtime_flags.coach_v2 off, check phones, back on).
Next Recommended Story: After the drill, plan the next Coach v2 story with the founder.
Blockers: None. One fresh-notification tap test (app open) not separately proven.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-26

# 2026-11-26: Build 51 available for the Coach v2 pilot

Current Phase: RunSmart 1.2.7 (51) is Testing in the owner-only RunSmart Internal TestFlight group.
Active Story: Verify the Today greeting, coach name in My coach, cold and warm run-notification taps, coach note push, and athlete reply push on the two pilot iPhones.
Next Recommended Story: Install build 51 on both pilot phones and complete the physical checks.
Blockers: TestFlight shows the Update action on the mirrored phone. The Mac can view the phone, but pointer input is not reaching the Mirroring window. Device results are pending.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-26

# 2026-11-26: Coach v2 push set up in production (functions, triggers, crons)

Current Phase: Coach Experience v2, TF-1b push delivery verification. The in-app pilot checks passed on builds 48/49.
Active Story: Batch B ops: coach_notify and coach_evening_summary deployed; four insert triggers and two crons read Vault.
Next Recommended Story: Confirm the coach saw the run alert, then verify a new coach note, athlete reply, and evening summary.
Blockers: On-device receipt for the fresh run and the remaining push types is pending.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-26

# 2026-11-26: Real names for athletes, coach and the Today greeting (supersedes PR #229)

Current Phase: Coach Experience v2 TF-1b; names fix and push tap fix merged, next archive is build 51.
Active Story: Names fix: Today greets by name, add-name card, roster tells unnamed athletes apart, coach edits own name.
Next Recommended Story: Archive build 51 from main, then check names and notification taps on both phones.
Blockers: None. 20261126100000_coach_display_name applied to production 2026-11-26 (prod 20261126140919).
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-26

# 2026-11-26: Coach push tap crash

Current Phase: Coach Experience v2, TF-1b push delivery verification.
Active Story: Complete iOS notification taps on the main actor.
Next Recommended Story: Retest fresh notification taps with RunSmart closed and already open on the coach iPhone 17, then verify note and reply pushes.
Blockers: Device verification requires a TestFlight build containing the callback change.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-26

# 2026-11-26: Coach v2 leave and Share fixes, candidate 1.2.7 (49)

Current Phase: Coach Experience v2 TF-1a build 49 available in RunSmart Internal for the owner.
Active Story: Verify the join consent actions on the iPhone 13, then retest leaving a coach on the approved device pair.
Next Recommended Story: Install build 49 from TestFlight. Check Share and Not now, obtain athlete consent, and validate both leave paths with a suitable test link.
Blockers: iPhone Mirroring is waiting for the Mac login. The prior athlete link is revoked and v2 sharing is off. The browser invite fallback returns 404 and the live association file omits the join route.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-26

# 2026-11-24: coach_message prompt upgrade and Hebrew safety (draft PR, not deployed)

Current Phase: OpenAI prompt upgrade on top of the merged model tiers (#253); Phase 2 approved by Nadav.
Active Story: Prompt upgrade done in a draft PR: Hebrew safety, flex week, debrief, weekly, shared chat core; live eval run.
Next Recommended Story: Nadav reviews the draft PR; then deploy coach_message (live AI flex weeks start) and set OPENAI_MODEL_FAST.
Blockers: Draft only; needs founder yes to merge and deploy. Eval key (Resumely) ran out of credits at about $0.43 total spend.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-24

# 2026-11-23: coach_message OpenAI model tiers (draft PR, not deployed)

Current Phase: OpenAI model migration before the 2027-01-14 shutdown of gpt-4.1-mini.
Active Story: coach_message reads OPENAI_MODEL_FAST, then OPENAI_MODEL, then gpt-4.1-mini; reasoning effort env; usage logs.
Next Recommended Story: fix flex_week 4 s timeout and 900-token cap (falls back on every model today), then set OPENAI_MODEL_FAST.
Blockers: function not deployed (by design); needs founder yes to merge and deploy.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-23

# 2026-11-23: Coach v2 Batch B database applied to production

Current Phase: Coach Experience v2, Phase 1 code complete; Batch A and Batch B migrations applied to prod (3 Batch B files).
Active Story: Ledger update: M2a, M2b and workout_adherence_state applied with prod versions.
Next Recommended Story: Nadav: APNs key and secrets, deploy coach_notify and coach_evening_summary, webhooks, crons; then TF-1.
Blockers: Push stays silent until APNS_* and COACH_NOTIFY_SECRET are set and the functions, webhooks and crons exist.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-23

# 2026-11-23: Coach v2 C7.6 evening summary with counts (PR, Batch B)

Current Phase: Coach Experience v2, Batch B. C7.6 iOS and web twin PRs open; 20261122120000 written, not applied.
Active Story: C7.6: coach_evening_summary hourly cron, 20:00 counts push, quiet-hours Yesterday, T2 Missed today filter, shared adherence SQL.
Next Recommended Story: Overseer review of C7.6; then Nadav applies Batch B and runs TF-1 with the kill-switch drill.
Blockers: Nadav: Batch B apply (M2a, M2b, C7.6 file), secrets, webhooks, flush and hourly crons, both deploys.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-23

# 2026-11-23: Coach v2 C7.5 push sender, M2b (ready PR, rebased after C7.10 merged)

Current Phase: Coach Experience v2, Batch B. C7.10 merged; C7.5 iOS #250 and web #180 ready, rebased on main; M2b written, not applied.
Active Story: C7.5: coach_notify (runs, flags, notes, replies), _shared/notify.ts, quiet hours, dedupe, burst collapse, M2b log and deferred tables.
Next Recommended Story: Founder yes to merge C7.5 (#250, #180); then C7.6 evening summary on notify.ts.
Blockers: Nadav: Batch B apply (M2a, M2b), APNs and COACH_NOTIFY_SECRET secrets, four webhooks, flush cron, coach_notify deploy.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-23

# 2026-11-23: Coach v2 C7.14 notification settings, coach and athlete (ready PR)

Current Phase: Coach Experience v2, Batch B. C7.14 PR #247 ready; no migration. C7.10 merged; turnOn wired to its T6/P10 flow.
Active Story: C7.14: coach T5 (Coach tab menu) and athlete (My coach) toggles, quiet hours, permission line, v2-gated.
Next Recommended Story: Overseer merge of C7.14; then C7.5 push sender and C7.6 evening summary.
Blockers: Sally light copy review of the athlete section header; APNs setup for device tests.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-23

# 2026-11-23: Coach v2 C7.10 remote push foundation, M2a (draft PR)

Current Phase: Coach Experience v2, Batch B start. C7.10 PRs open in iOS and web twin; M2a written, not applied; APNs secrets not set.
Active Story: C7.10: push_tokens + notification_prefs (M2a), _shared/apns.ts, dev-only push_selftest, T6/P10 prompts, tap router, sign-out unregister.
Next Recommended Story: Overseer review of C7.10; then C7.5 push sender (M2b) on top of apns.ts.
Blockers: Nadav: APNs .p8 key, Push capability on the App ID (signed builds need it), APNS_* secrets, apply M2a in Batch B.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-23

# 2026-11-23: Coach v2 Batch A applied to production

Current Phase: Coach Experience v2, R1 Batch A applied to prod (7 files); Batch B track in review (C7.10 #248, C7.14 #247).
Active Story: Ledger update: Batch A rows applied with prod versions, pre-v2 rows verified, M13 not needed, prod-only drift logged.
Next Recommended Story: Merge C7.10 then C7.14; add athlete_display_name_placeholder to both repos; add a pilot coach, then TF-1a.
Blockers: v2 stays off until Nadav adds a row to coach_v2_pilot_coaches or testers run TestFlight builds; APNs setup for push.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-23

# 2026-11-22: Coach v2 C7.16 beginner milestones and one-tap praise (draft PR)

Current Phase: Coach Experience v2, R1 last story. C7.16 draft PR open in iOS only; no migration (STEP 1 check), so no web twin.
Active Story: C7.16: First run, First full week, Longest run, Quiet 3 days tags on Coach Today; 👏 🔥 Great job reactions via coach feedback.
Next Recommended Story: Overseer review of C7.16; then Nadav applies Batch A and runs TF-1a on a phone.
Blockers: Nadav applies Batch A (M0, M0b, M5a, M1a, M3, M4, M1b, M5b) before v2 shows anything; none for this PR.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-23

# 2026-11-23: Coach v2 C7.7 athlete replies to a coach note (ready PR, C7.11 catch-up)

Current Phase: Coach Experience v2, R1 Batch A, C7.7. iOS #245 and web #176 ready; main merged after C7.11; M4 not applied.
Active Story: C7.7 catch-up: CI rows list M5b, reply read in C7.11 parity test, removal case in replies test, ledger M5b merged.
Next Recommended Story: Overseer merges C7.7 (iOS #245, then web #176); then C7.16 milestones.
Blockers: Nadav applies Batch A (M0, M5a, M1a, M3, M1b, M5b, M4) after the Grok Bot audit and the 1.2.6 regression.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-23

# 2026-11-22: Coach v2 C7.11 coach removes an athlete, M5b (draft PR)

Current Phase: Coach Experience v2, R1 wave 4, lane B. C7.11 in draft PRs (iOS + web twin); M5b written, not applied.
Active Story: C7.11: Remove {Athlete}, end_coach_link shared with leave_coach, one-time athlete line, left/removed events.
Next Recommended Story: C7.16 milestones (lane B) after C7.1/C7.2; Batch A apply after the Grok Bot audit.
Blockers: Nadav applies Batch A incl. M5b; Sally light copy review of the remove sheet lines.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-22

# 2026-11-22: Coach v2 C7.4 pain / something off flag (draft PR)

Current Phase: Coach Experience v2, R1 wave 4, lane A. C7.4 draft PR open in iOS and web; M1b not applied.
Active Story: C7.4: M1b flags table and RPCs, new_flags in roster summary, P7 flag row, pain group on Coach Today.
Next Recommended Story: Overseer review of C7.4; lane B wires CoachFlagBlock into day detail; then C7.7 (lane A).
Blockers: Nadav applies Batch A (M0, M5a, M1a, M3, M1b) after the Grok Bot audit and the 1.2.6 regression.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-22

# 2026-11-22: Coach v2 C7.3 AC4 coach day detail shows effort and note (draft PR)

Current Phase: Coach Experience v2, R1 wave 4, lane B. C7.3 AC4 follow-up in a draft PR; SwiftUI only, no migration.
Active Story: C7.3 AC4: coach day detail shows "Effort 7/10" and the athlete's quoted note under Actual, flag-gated.
Next Recommended Story: C7.11 coach removes an athlete (lane B, M5b), after this PR merges.
Blockers: None for this PR. Batch A (M0, M5a, M1a, M3) still waits for Nadav; effort and notes show only after M1a.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-22

# 2026-11-22: Coach v2 C7.2 "New since last visit" markers and coach events merged

Current Phase: Coach Experience v2, R1 wave 3, lane B. C7.2 merged in iOS and web with founder yes; M3 not applied.
Active Story: C7.2: M3 seen and events tables, four RPCs, New to review group, "{n} new" markers, outbox, analytics.
Next Recommended Story: C7.11 (lane B); it logs left/removed events into M3.
Blockers: Nadav applies Batch A (M0, M5a, M1a, M3) after the Grok Bot audit and the 1.2.6 regression.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-22

# 2026-11-22: Coach v2 C7.3 RPE and note sharing merged

Current Phase: Coach Experience v2, R1 wave 3, lane A. C7.3 merged in iOS and web with founder yes; M1a not applied.
Active Story: C7.3 sync RPE and notes to the coach behind consent v2, hide toggle, 14-day RPE backfill, bidi helpers.
Next Recommended Story: C7.4 (lane A); lane B wires "Effort 7/10" and the note into coach day detail.
Blockers: Nadav applies Batch A (gate, M5a, M1a) after the Grok Bot audit and the 1.2.6 regression.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-22

# 2026-11-22: Coach v2 C7.1 Coach Today with 7-day dots merged

Current Phase: Coach Experience v2, wave 2 (lane B). C7.1 merged with founder yes; SwiftUI only, no migration, no new RPC.
Active Story: C7.1 built: dots, groups, chips, no re-sort pill, states, VoiceOver, RTL; passed overseer review.
Next Recommended Story: Wave 3: C7.2 "New since last visit" (lane B, writes M3) and C7.3 (lane A, writes M1a).
Blockers: None for lane B; C7.2 needs Batch A M3 written, not applied.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-22

# 2026-11-22: Coach v2 C7.8 consent v2 and one-time notice merged

Current Phase: Coach Experience v2, R1 wave 2, lane A. C7.8 merged in iOS and web with founder yes; M5a not applied.
Active Story: C7.8 consent v2: M5a migration, ack and status RPCs, P8 and P9 sheets, leave sheet lines, analytics.
Next Recommended Story: C7.3 (lane A), gated by coach_v2_sharing_allowed.
Blockers: Nadav applies Batch A (gate, then M5a) after the Grok Bot audit and the 1.2.6 regression.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-22

# 2026-11-22: Coach v2 C7.0 gate, kill switch and pilot allowlist merged

Current Phase: Coach Experience v2, wave 1 (Gate lane). C7.0 merged in iOS and web with founder yes; M0 not applied.
Active Story: C7.0 passed overseer review after round 1 (capability report, no report before flags read).
Next Recommended Story: Wave 2 after C7.0 merges: C7.8 (lane A), C7.1 (lane B), C7.10 (lane C).
Blockers: Nadav applies M0 in Batch A after the Grok Bot audit and 1.2.6 regression.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-22

# 2026-11-21: Coach v2 C0.2 migration ledger, drift script, metrics doc

Current Phase: Coach Experience v2, R0 ground truth. C0.2 docs-only draft PR open; no product code or SQL.
Active Story: C0.2 done: ledger, drift script (17 files, 0 drift), metrics doc. Reviewed; merging with founder yes.
Next Recommended Story: C7.0 gate plus kill switch (PR #234, reviewed), then wave 2: C7.8 and C7.1.
Blockers: N2: 6 v1 coach migrations (20261118100000 to 180000) possibly unapplied in prod.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-21

# 2026-11-20: Coach Experience v2 refined plan (C0.1)

Current Phase: 1.2.6 (46) in App Review; Coach v2 refined plan written as a docs-only draft PR.
Active Story: C0.1 refined plan; N1 decided B (dark App Store build, per-coach allowlist table). Waiting for plan approval.
Next Recommended Story: C0.2 migration mirror check plus C7.0 gate, kill switch and pilot-coach allowlist, after plan approval.
Blockers: Founder plan approval; confirm 6 v1 coach migrations applied in production; APNs setup.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-20

# 2026-11-23: Debrief event and debug compare (#240, base main)

Current Phase: debrief stack: #232 and #237 merged to main; #240 retargeted to main, last of the stack.
Active Story: #240 `run_debrief_generated` with trigger, no event on cancel, live-only compare; CodeRabbit finding fixed (cancelled attempt skips event).
Next Recommended Story: Nadav merges #240 when CI is green; then PostHog flag `runsmart-on-device-debrief` and the device test.
Blockers: CI needs a macOS runner (one run was cancelled for GitHub capacity).
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-23

# 2026-11-22: On-device debrief, opt-in Settings toggle (draft PR, stacked on #232)

Current Phase: 1.2.6 (46) live; Apple membership plan PR 2. Founder chose a Settings toggle on 2026-11-22.
Active Story: `OnDeviceDebriefGenerator` (Foundation Models, English only, off by default); toggle "Post-run summary on this iPhone" in Run preferences.
Next Recommended Story: PR 3, `run_debrief_generated` PostHog event and debug compare mode; then founder rates 10 real runs.
Blockers: toggle not seen on screen yet: needs a signed-in English iPhone with Apple Intelligence on.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-22

# 2026-11-21: Debrief generator protocol (draft PR, no behavior change)

Current Phase: 1.2.6 (46) live on the App Store; Apple membership plan PR 1 of the on-device debrief experiment.
Active Story: `RunDebriefGenerating` protocol and `RunDebriefPipeline`; cloud debrief moved into `CloudRunDebriefGenerator`, same order and fallback.
Next Recommended Story: PR 2, on-device generator as a small opt-in (English, eligible devices); needs Nadav's call on the opt-in surface.
Blockers: none for this PR; draft only, Nadav merges.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.

# 2026-11-21: Xcode Cloud archive backend check (draft PR)

Current Phase: 1.2.6 (46) live on the App Store since 2026-11-20; Apple membership follow-ups.
Active Story: plan PR 5, `ci_scripts/ci_post_xcodebuild.sh` runs the release backend check on Xcode Cloud archives.
Next Recommended Story: Nadav OKs and creates the Xcode Cloud workflow; then debrief PRs 1-3 (on-device debrief as small opt-in).
Blockers: Xcode Cloud and App Store Connect setup need founder OK.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-21

# 2026-11-20: RunSmart 1.2.6 (46) submitted to App Review

Current Phase: 1.2.6 (46) Waiting for Review; auto-release to all users on approval. PR #227 merged (8f181b1).
Active Story: None; waiting on Apple review.
Next Recommended Story: Add human-coach line to web privacy policy; after approval, revoke reviewer coach link 3a4130fd.
Blockers: None for review. Age rating Location Sharing answers due 2027-01-15.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-20

# 2026-11-19: Release 1.2.6 (46) to App Store review

Current Phase: Release 1.2.6 (46): Coach Mode on for all Release builds, plus Live Activity and weekly widget.
Active Story: ASC 1.2.6 draft filled with build 46, What's New, review notes; not submitted.
Next Recommended Story: Founder creates reviewer coach and athlete accounts, approves the coach_profiles insert, then Submit for Review.
Blockers: Reviewer linked to pilot coach (done). Privacy policy line, PR #227 merge and Submit need founder.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-19

# 2026-11-19: Live Activity, Codex review fixes on main

Current Phase: Live Activity upgrade merged (#220 to #225); this PR fixes three open Codex findings.
Active Story: Widget weekly km refreshes on run changes and counts merged runs once; debrief link opens the run's report.
Next Recommended Story: Founder device test of docs/qa/live-activity-device-checklist.md.
Blockers: App Group portal setup before any device build; physical-iPhone checklist.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-19

# 2026-11-19: Guided workout pace on Live Activities

Current Phase: Live Activity follow-up after PRs #220–#224.
Active Story: The existing Live Activity compares pace with the current guide step’s target and shows neutral pace when that step has no target.
Apple Developer: Verified App Group `group.com.runsmart.lite` on team `8VC4R5M425` for both the app and Live Activity extension.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Next Recommended Story: Regenerate provisioning profiles for both identifiers and run the physical-iPhone checklist on a Dynamic Island device.

# 2026-11-19: Live Activity PRs reviewed and fixed (parallel track)

Current Phase: Live Activity upgrade; stacked draft PRs #220 to #224 reviewed (two models on #221), all findings fixed.
Active Story: Founder device test of docs/qa/live-activity-device-checklist.md, then review #220 first.
Next Recommended Story: Follow-up: interval workouts should compare pace with the current guide step's target.
Blockers: App Group portal setup before any device build; physical-iPhone checklist; #220 needs current-head review.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-19

# 2026-11-19: Live Activity PR 5, in-app switch (parallel track)

Current Phase: Live Activity upgrade done in code; stacked draft PRs #220 to #224 await founder device test. Coach Mode pilot unchanged.
Active Story: PR 5 in-app Live Activity switch in Run preferences, plus the full device checklist.
Next Recommended Story: Founder runs docs/qa/live-activity-device-checklist.md on an iPhone, then reviews #220 first.
Blockers: App Group portal setup; Tier 2 reviews for #221 (entitlements) before merge; physical-iPhone checks.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-19

# 2026-11-19: Live Activity PR 4, small weekly widget (parallel track)

Current Phase: Live Activity upgrade, stacked draft PRs #220, #221, #222; PR 4 widget now. Coach Mode pilot unchanged.
Active Story: PR 4 small home-screen widget: weekly km ring from App Group snapshot, Run in progress while live.
Next Recommended Story: PR 5, in-app Live Activity on/off switch and polish.
Blockers: App Group must be enabled in the developer portal before a device build; device checklist pending.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-19

# 2026-11-19: Live Activity PR 3, hybrid B/A layout (parallel track)

Current Phase: Live Activity upgrade, stacked draft PRs #220 (fixes) and #221 (App Group); PR 3 layout now. Coach Mode pilot unchanged.
Active Story: PR 3 hybrid layout: target-pace run shows pace vs target and goal ring; free run shows time and distance.
Next Recommended Story: PR 4, small home-screen widget with weekly km ring from the App Group snapshot.
Blockers: Lock Screen buttons and background GPS still need a physical iPhone; simulator checks passed.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-19

# 2026-11-19: Live Activity PR 1, App Group and widget snapshot (parallel track)

Current Phase: Live Activity upgrade, stacked draft PRs; PR 2 fixes open as #220. Coach Mode pilot below unchanged.
Active Story: PR 1 App Group group.com.runsmart.lite and weekly widget snapshot, no UI.
Next Recommended Story: PR 3, hybrid B/A Live Activity layout (target pace run vs free run).
Blockers: App Group must be enabled for both bundle IDs in the developer portal before a device build.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-19

# 2026-11-19: Live Activity PR 2, fixes with no visual change (parallel track)

Current Phase: Live Activity upgrade; founder chose hybrid B/A; PR 2 (fixes) built first. Coach Mode pilot below unchanged.
Active Story: PR 2 Live Activity fixes: intents in app target, app-shell coordinator, crash adoption, throttle, stale state.
Next Recommended Story: PR 1, App Group and shared snapshot store; then PR 3, 4, 5 stacked.
Blockers: Lock Screen buttons, background GPS, force-quit need a physical iPhone (docs/qa/live-activity-device-checklist.md).
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-19

# 2026-11-19: Coach Mode pilot TestFlight build 1.2.6 (44)

Current Phase: Coach Mode pilot launch; flag on in TestFlight (#217 merged), migrations on production.
Active Story: Upload 1.2.6 (44) to TestFlight for the two-phone pilot test.
Next Recommended Story: Flag the coach account, install on two phones, run tasks/coach-pilot-testing.md.
Blockers: None in code; web-repo migration mirror still open.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-19

# 2026-11-19: Coach Mode pilot, on in TestFlight builds

Current Phase: Coach Mode pilot launch; all 21 stories merged and all Coach Mode migrations on production (checked 2026-11-19).
Active Story: Coach Mode turns on in TestFlight builds, stays off in the App Store build; two-phone guide in tasks/coach-pilot-testing.md.
Next Recommended Story: Upload a TestFlight build, flag the coach account, run the two-phone test script.
Blockers: TestFlight upload needs founder yes; migrations still to mirror to the web repo.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-19

# 2026-11-18: Coach Mode pre-pilot stories all merged

Current Phase: Coach Mode pilot; all 21 pre-pilot stories merged (6.3 #212, 3.4 #213, follow-up #210).
Active Story: None. Six migrations wait for founder apply and web-repo mirror, listed in tasks/coach-mode-status.md.
Next Recommended Story: Founder applies migrations 20261118100000 to 20261118180000 in order, then pilot QA on device.
Blockers: Migrations not applied.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-18

# 2026-11-18: 3.2 follow-up, Plan scrolls to standalone week notes (#210)

Current Phase: Coach Mode pilot; #210 merged with main after #211, no migration.
Active Story: Plan scrolls to a week note whose week has no workouts; cancellation-aware read test. This Week target dropped, #211 owns it.
Next Recommended Story: Founder merges #210; then #212 (6.3) and #213 (3.4).
Blockers: None.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.

# 2026-11-18: Coach Mode story 3.4, coach welcome note

Current Phase: Coach Mode pilot, story 3.4 on `feat/coach-welcome-note`.
Active Story: Default welcome editor, unread per-athlete overrides, signed welcome card on Today; rejoining athletes get a fresh welcome.
Next Recommended Story: Review the PR, mirror the migration to the web repo, and apply it after review.
Blockers: Founder review and migration application pending.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.

# 2026-11-18: Coach Mode story 6.3, athlete hides one run's map

Current Phase: Coach Mode pilot, story 6.3 on `feat/hide-run-map` (#212); migration `20261118170000_set_run_route_hidden.sql` waits for founder apply.
Active Story: Per-run "Hide map from {Coach}" on post-run and run detail; hide before upload withholds the route; owner RPC flips shared and hidden.
Next Recommended Story: Founder merges #212, applies the migration and mirrors it to the web repo; then 3.4 (#213).
Blockers: Migration not applied; until it is, hiding an uploaded map fails and stays queued.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.

# 2026-11-18: Two-model sensitive PR review

Current Phase: Review workflow simplification requested by the founder.
Active Story: Keep path classification and PR checks; remove the manual Sensitive gate. Sensitive PRs use two independent distinct-model reviews and passing checks.
Blockers: None. Two-model reviews are recorded on the PR; Agentic OS policy is merged and the Steward automation is updated.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-18

# 2026-11-18: CI, Supabase matrix port clash

Current Phase: Coach Mode pilot; CI fix on `ci/sql-port-clash`, workflow only, no SQL.
Active Story: Preserve existing reserved ports and reserve Supabase CLI ports 54320-54329 so outbound connections never take 54322 before Postgres binds; log port owners on failure.
Next Recommended Story: Founder merges this, then re-runs SQL checks on #212 and #213.
Blockers: None.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-18

# 2026-11-18: Coach Mode story 3.3, coach visible on Today and the Plan

Current Phase: Coach Mode pilot, story 3.3 on `feat/coached-by-today-plan`; migration `get_my_coach()` waits for founder apply.
Active Story: "Coached by" strip and unread coach cards on Today; coach plan title on Plan; one CoachPresence gate; hooks for 3.4/4.3/5.2/5.4.
Next Recommended Story: Founder merges #210 and this PR, applies get_my_coach.sql and mirrors it to the web repo; then 3.4.
Blockers: Migration not applied; until it is, the Plan keeps the solo title under the strip.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-18

# 2026-11-18: Coach Mode story 2.4, athlete detail

Current Phase: Coach Mode pilot foundation, story 2.4 on `feat/coach-athlete-detail`, stacked on 2.3 (#204).
Active Story: Coach opens an athlete: two-week strip, day detail with planned vs actual, matched-by-date, revoked and no-plan states. Read-only.
Next Recommended Story: Founder merges #204 then this PR; then 3.1 coach feedback.
Blockers: Stacked on #204; retarget to main after #204 merges.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-18

# 2026-11-18: Coach Mode story 2.3, athlete list review fixes

Current Phase: Coach Mode pilot foundation, story 2.3 (PR #204) review fixes.
Active Story: Rest days no longer count as planned or missed; roster sorts by status group first, so Needs attention ordering is stable.
Next Recommended Story: Founder merges #204, then 2.4 athlete detail. Race-date Gregorian fix is merged in #205.
Blockers: Current-head review and CI are being refreshed after merging #205 into this branch.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-18

# 2026-11-18: Group race date written as Gregorian (follow-up to #197)

Current Phase: Coach Mode pilot foundation, follow-up fix to story 1.7.
Active Story: Group Plan race date now serializes and parses with a Gregorian calendar, whatever calendar the coach's phone uses.
Next Recommended Story: Founder merges this and #204, then 2.4 athlete detail.
Blockers: None. No migration.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-18

# 2026-11-17: Coach Mode story 1.8, group plan on join

Current Phase: Coach Mode pilot foundation.
Active Story: When an athlete taps Share for a Group Plan coach, they confirm the group plan, their phone generates it, and only then does `join_coach` run. Individual Plans still join on Share. Migration `20261117160000_lookup_invite_group_plan.sql` replaces `lookup_invite(text)` so it also returns `plan_mode` and, for a group coach, the group settings. `join_coach` is unchanged. Not applied to production. Nadav applies it. Copy the same file to `Running-coach-/v0/supabase/migrations/`.
A race more than 16 weeks out asks the generator for 16 weeks and starts the plan on the race date minus 16 weeks (the final 16 weeks). Before that date, Today keeps the existing empty-workout state. If the plan is saved and `join_coach` then fails, Retry joins again and does not generate again. Cancel leaves that new plan in place and the athlete unlinked.
Next Recommended Story: 2.2 or 6.4, not this branch.
Blockers: migration not applied. Group confirm stays hidden until it is, because an older `lookup_invite` has no `plan_mode` and the app keeps Story 1.3's immediate join.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-17

# 2026-11-15: Coach Mode adherence follow-up

Current Phase: Coach Mode pilot foundation.
Active Story: Make the workout completion and run association atomic, retain only one retry with the matching run and its actuals, and rank new HealthKit runs as a batch.
Next Recommended Story: Verify a real in-app run and a third-party HealthKit run produce the expected row links before implementing the Coach adherence view.
Blockers: `20261117120000_complete_run_workout.sql` must be mirrored in the web repo and applied before the updated iOS client is released. The new client uses the owner-scoped RPC for completion writes. Stage the DB migration first, validate the exact pilot build, and keep pilot participants on that build so older clients do not replay split writes. Upgrade recovery completes persisted links to incomplete active workouts using actuals from the linked run, including links older than the normal 30-day heuristic window. Legacy split payloads without a proven run association are never replayed.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.

# 2026-11-15: Coach Mode story 1.3, athlete joins a coach with consent

Current Phase: unchanged; Coach Mode (human coaches) epic 1, branch `feat/join-coach-consent`.
Active Story: migration `20261115091000_coach_athlete_links.sql` (table `coach_athlete_links`, RPCs `lookup_invite` returning invite id, `join_coach(code, expected_invite_id, expected_coach_id, expected_athlete_id)`, `my_coach_link`). Settings → "Join a coach" (only when not linked) leads to the code field and the consent screen. A signed-out person uses "Join a coach" on the sign-in screen, which stays on sign-in; after sign-in and any required onboarding they get an empty code field. There is no guest code entry. Share joins only the invite and coach on the consent screen for the athlete who saw it. The server returns the persisted link ID and consent timestamp. If the code now names someone else, the app shows "This code now belongs to {name}", drops the previous consent, and waits for a new Share tap. Not now does not join. Not applied to production. Nadav applies this migration himself. Do not apply an older copy. Do not mirror it to the web repo yet.
Follow-up before any pilot: Story 1.5 MUST ship athlete "Leave coach" plus a revoke RPC before the pilot. Leaving cuts off all coach access. The consent sentence "You can leave anytime in Settings" stays. Join is not held for this.
Next Recommended Story: After the founder merges 1.3, prioritize 1.5 (Leave coach) before the pilot. 1.4 adds invite links. Coached-by header is 3.3.
Blockers: migration not applied to production yet.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-15

# 2026-11-14: Coach Mode story 1.2, coach role and invite code

Current Phase: unchanged; Coach Mode (human coaches) epic 1, branch `feat/coach-role-invite`.
Active Story: migration `20261114210000_coach_role_and_invites.sql` (tables `coach_profiles`, `coach_invites`, RPC `get_or_create_my_invite()`), a Coach tab for flagged coaches only, and the invite section (code, link, Copy, Share). Not applied to production; Nadav applies after review. The web repo `Running-coach-` needs the same file in `v0/supabase/migrations/`. Flag a coach with `insert into coach_profiles (user_id, display_name) values ('<uuid>', 'Dana');`. "Coach" here is the human coach, unrelated to the AI coach (`coach_message`, `coaching_style`).
Next Recommended Story: 1.3 (athlete joins with consent, `coach_athlete_links`), then 1.4 (invite link opens the app).
Blockers: migration not applied to production yet.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-14

# 2026-11-14: Workout completion save (story 0.1)

Current Phase: unchanged.
Active Story: completed runs mark the planned workout done. `actual_pace` is sent as integer seconds/km (no migration). Failed updates are queued and retried on launch and foreground, dropped after 5 attempts.
Next Recommended Story: Story 0.2 (match logic / `runs.workout_id` / backfill). Not this PR.
Blockers: none. Post-release check: `select count(*) from workouts where completed = true and completed_at > '<release date>';`
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-14

# 2026-11-13: Two Swift 6 errors-in-waiting fixed

Current Phase: unchanged; audit item 1 decided by the founder.
Active Story: RunSessionCheckpoint is nonisolated (encoded on the checkpoint queue); StravaUploadCoordinator resolves main-actor singletons inside init, not in default arguments.
Next Recommended Story: the 8 remaining main-actor warnings (LocalRunCueService, analytics, training load, route snapshot).
Blockers: none.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-13

# 2026-11-11: Repo audit, unused views removed

Current Phase: unchanged; repo hygiene pass on `claude/2026-11-11-ios-repo-audit`.
Active Story: delete 4 unreachable views, move 2 reports out of the Xcode project bundle, list the rest for review.
Next Recommended Story: founder review of docs/audits/2026-11-11-repo-audit.md, item 1 (two Swift 6 concurrency errors) first.
Blockers: none. PR #179 Tier 1, code-reviewer APPROVED, awaiting founder merge.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-11

## 2026-11-18 Story 3.2 follow-up, Plan scroll and read test
- Current Phase: Coach Mode Phase 3; 3.2 merged (#208), follow-up #210 open
- Active Story: Plan scrolls to any week note; cancellation-aware read test
- Next Recommended Story: 3.3 Today card and Coached-by header
- Blockers: #209 (6.2) waits for founder merge yes; migrations not applied
- Last Validation: full suite 1065 passed, 0 failed on iPhone 17 simulator
- Last Updated: 2026-11-18

## 2026-11-18 Story 6.2 coach sees route map
- Current Phase: Coach Mode Phase 6, coach route map (6.2) in review
- Active Story: 6.2 coach_get_run_route RPC and C6 map block with four states
- Next Recommended Story: 6.3 athlete hides one run's map, after 6.2 merges
- Blockers: migration 20261118140000 not applied; founder applies after review
- Last Validation: full suite 1049 passed, 0 failed; coach_run_route SQL suite runs in CI
## 2026-11-18 Story 3.2 athlete sees coach feedback
- Current Phase: Coach Mode Phase 3, athlete feedback (3.2) in review
- Active Story: 3.2 notes pinned on runs and weeks, Today badge, pending review line, My coach list
- Next Recommended Story: 3.3 Today card and Coached-by header, after 3.2 merges
- Blockers: migrations 20261118100000 and 20261118120000 not applied; founder applies after review
- Last Validation: full suite 1063 passed, 0 failed; athlete_feedback_read SQL suite runs in CI
- Last Updated: 2026-11-18

## 2026-11-18 Story 3.1 coach feedback write
- Current Phase: Coach Mode Phase 3, coach feedback (3.1) in review
- Active Story: 3.1 coach writes feedback on a run or a week, with drafts and offline queue
- Next Recommended Story: 3.2 athlete sees coach feedback, after the 3.1 PR merges and the migration is applied
- Blockers: migration 20261118100000_coach_feedback not applied; founder applies after review
- Last Validation: full suite 1043 passed, 0 failed; SQL suite with revision checks runs in CI
- Last Updated: 2026-11-18

## 2026-11-18 Story 2.4 review fix (#206)
- Current Phase: Coach Mode Phase 2, athlete detail (2.4) in review
- Active Story: 2.4 fix, no-plan athletes keep their recorded runs visible as extra runs
- Next Recommended Story: 3.1 coach feedback, after #206 merges
- Blockers: none; founder merges #206
- Last Validation: full suite 1043 passed, 0 failed; SQL suite with revision checks runs in CI
- Last Updated: 2026-11-18

## 2026-11-14 — Story 0.2: runs link to their workout (PR open, not merged)

**Status:** In review on `feat/run-workout-link`. **Active Story:** coach-mode 0.2. **Next:** Nadav applies `supabase/migrations/20261114130000_runs_workout_link.sql` after review (and copies it to the web repo `Running-coach-/v0/supabase/migrations/`), then merge.
Live schema check (production `dxqglotcyirxzyqaxqln`, read-only): `runs.workout_id` did not exist, so the migration adds it (uuid, nullable, FK to `workouts.id` ON DELETE SET NULL, guarded and idempotent) and a partial unique index `runs_workout_id_unique`. After a match, `completeBestMatchingWorkout` sets `runs.workout_id` by `(auth_user_id, source_provider, source_activity_id)` only while the run has none; a queued or not-yet-synced link retries from `RunWorkoutLinkOutbox`. Health, Garmin and in-app runs share that path. A per-account, once-per-install 30-day backfill logs matched/unmatched first (debug dry-run: `-runsmart.debug.runWorkoutBackfillDryRun YES`). Match thresholds unchanged.
**Review fixes (2026-11-15):** migration now has a `runs_enforce_workout_owner` trigger (a run may only link a workout its owner owns), tested in a throwaway Postgres (`supabase/tests/runs_workout_link*.sql`); the link retry queue has a one-pass gate; the backfill skips hidden runs.
**Last Validation:** full suite, iPhone 17 Pro simulator: 888 passed / 0 failed / 1 skipped (21 new tests in `RunWorkoutLinkTests`); SQL test PASS. The link write itself is not covered by a unit test (needs the migrated database).
**Last Updated:** 2026-11-14

## 2026-11-07 — Build 41 Watch round trip passed; PR165 review findings fixed

**Status:** In review. **Current Phase:** Watch release candidate. **Active Story:** PR #165 review fixes and merge of `main` (public 1.2.4). **Last Completed Story:** physical Watch round trip on 1.2.3 (41). **Next Recommended Story:** un-draft PR #165 after a green suite, then cut the 1.2.5 candidate with the Watch app. **Blockers:** none known.

**Physical Watch QA on build 41: PASS, by owner report.** The founder reported on 2026-11-07 that the external tester confirmed both checks: the planned workout appears on the Apple Watch, and the completed run saves back to the iPhone. App Store Connect, read live the same day, shows the tester's iPhone account on 1.2.3 (41) with 14 sessions, no crashes and no TestFlight feedback entries. This closes the "final candidate Watch round trip remains pending" item from 2026-11-02.

**Review findings fixed (8 open threads at head `7d2f9fd`).** Recovery ownership is now bound at the first failed Health import and never adopted by the account that later resolves the lookup; `HealthKitDeferredCompletion.process` rejects ownerless recoveries (Codex P2, CodeRabbit Major). Ownerless records from older builds stay inert rather than guessing an owner. An empty plan workout list keeps deferred completion pending. An unchanged Health route keeps its stored point IDs, so it no longer re-uploads and clears the route match on every sync. The daily wellness snapshot is saved before a failed workout read returns. The exact-ID completion path reloads the run and skips a hidden or removed one. Health-driven plan completion refreshes Apple Watch exports before the plan notification. The tester's email and name were replaced with "the external tester" in five public files; earlier commits still hold them in history.

**Last Validation:** 2026-11-07, merged result (`2c232a0`, branch plus `origin/main`): full suite on iPhone 17 Pro simulator, **863 tests: 862 passed / 0 failed / 1 skipped** (the existing opt-in map-render skip), `TEST SUCCEEDED`. All 5 new and 3 updated recovery/merge tests pass. A second-model review then found that `refreshAppleWorkoutExports` did not recheck the account after its plan fetch, now reached on every Health sync; fixed with a recheck, full suite rerun: same 862 / 0 / 1, `TEST SUCCEEDED`. Version stays 1.2.3 (41) on this branch; `origin/main` still carries 1.2.2 (40) although 1.2.4 (42) is live, so the next candidate must be 1.2.5 (43) or higher.
**Last Updated: 2026-11-07**

## 2026-11-02 — Watch beta accepted by tester; integrated candidate 1.2.3 (41)

Owner reports the external tester completed beta38 tests and all looked good; accepted as tester-reported paired-device evidence. Correct tester the external tester installed on iPhone15ProMax/iOS27.0.1. Reconciled PR165 with main3c2d679 without rewriting history; retained both records and current iPhone features. Reproduced failed→successful unassociated Health lookup losing completion. Deferred recovery persists owner/target, survives transient failure/relaunch, yields to exact Health identity and cannot rematch replacements or replay reports. Independent QA's account-switch/new-exact-ID races fixed with regressions. Final simulator suite: **841 passed /0failed /1existing opt-in map-render skip**,33Watch tests pass. Version1.2.3(41) allocated after live ASC latest40 complete. Source4f20bc0 pushed to PR165; main now mergeable. Signed archive/signatures/versions/HealthKit/privacy/dSYMs and actual-artifact backend HTTP200 pass. Owner approved signing; exported IPA distribution signatures/debugging disabled/dSYMs and actual IPA backend HTTP200 pass. Upload/processing succeeded; build UUIDc554c551-d5d0-4b50-8ffd-6da19b4ea9da attached to Apple Watch Beta. What to Test saved; automatic notification enabled; beta review submitted and live group table verifies Waiting for Review. No public submission/release; final candidate Watch round trip remains pending. See docs/qa/releases/1.2.3-watch-candidate/ and docs/plans/2026-11-02-watch-release-candidate.md. Clean temporary clone protects original worktrees: /private/tmp/runsmart-watch-release-20261102.

## 2026-11-05 — T7 coach tones merged (PR #176); PR #174 merged

**Status:** PR #174 (1.2.2 release source) merged into `main` on founder's yes, so `main` now matches the live 1.2.2 build. T7 merged into `main` through PR #176 on founder's yes. Founder chose to skip the pre-merge device listening test and check the tones in production. No version bump, no archive, no upload.
**Current Phase:** One tone list (Motivating, Calm, Technical), a saved choice, and that choice on offline cue wording, speech rate and pitch. The AI cue request sends `coachingStyle`.
**Active Story:** none. T7 is in `main`, waiting for the next release build.
**Last Completed Story:** T7 code plus a review fix: sign-out and demo mode now reset the spoken tone, so a previous account's tone is not kept on the phone. `.gitignore` line for `.track-status.md` left uncommitted (tooling, not T7).
**Next Recommended Story:** Optional: a Play button on the Coaching Tone preview so the runner can hear each tone without running. Founder listening test on a physical iPhone after the next archive (build number above 40). Separately approve or reject `docs/qa/2026-10-31-voice-web-change.md` before the web route is edited.
**Blockers:** No device listening evidence. `VOICE_COACH_ENABLED` in production unverified. Web route change not applied, so the server ignores `coachingStyle`. Codex review out of credits.
**Last Validation:** 2026-11-05, full `xcodebuild test` on T7 merged with `main` (incl. #174), iPhone 17 Pro simulator, iOS 26.5: TEST SUCCEEDED, 825 passed, 0 failed, 1 skipped (`RunSharePosterRenderTests.testMapPostersRenderAtExportSize`, needs `TEST_RUNNER_RUN_SHARE_RENDER_DIR`). Not checked on a device.
**Last Updated:** 2026-11-05

## 2026-11-04 — 1.2.2 is live on the App Store

**Status:** 1.2.2 is public on the App Store since 2026-10-30 15:13 UTC (Apple lookup API, id 6768297840, polled 3 times with varying URLs on 2026-11-04, all agree). The public lookup does not show the build number. PR #174 records 1.2.2 (40) as the build selected in the ASC 1.2.2 draft, so the live build is most likely 40. Not checked in App Store Connect.
**Current Phase:** 1.2.2 live. Main does not hold the release source yet: it sits on `codex/release-1-2-2`, PR #174 (draft, 2 commits ahead of main).
**Active Story:** none. This entry only records the release.
**Last Completed Story:** 1.2.2 shipped (build most likely 40, see Status): satellite run sharing (PRs #171, #172), plan recovery and plan-failure analytics (PR #173), stats-only fallback when MapKit cannot load. Apple Watch PR #165 is not in this release.
**Next Recommended Story:** merge PR #174 so main matches the live build. Its progress entry also goes at the top of this file, so keep both entries when resolving. Then confirm in App Store Connect that the live build is 40.
**Blockers:** none.
**Last Validation:** 2026-11-04: Apple lookup API, 3 of 3 polls returned version 1.2.2, release date 2026-10-30T15:13:05Z. Docs only, no tests run.
**Last Updated:** 2026-11-04

Older entries: [tasks/archive/progress-to-2026-10-29.md](archive/progress-to-2026-10-29.md).

# 2026-11-17: Coach Mode story 2.2, coach reads linked athletes

Current Phase: Coach Mode. Branch `feat/coach-read-rpcs`.
Active Story: migration `20261117164500_coach_read_rpcs.sql` (`is_active_coach_of`, `athlete_display_name`, `coach_list_athletes`, `coach_get_athlete_plan`, `coach_get_athletes_workouts`, `coach_get_athletes_runs`) and `CoachReadService`. No UI. RLS on existing tables is unchanged. Not applied to production. The web repo needs the same migration file.
Next Recommended Story: 2.3, the athlete list, after this migration is applied.
Blockers: migration not applied. Run dates are the UTC date of `runs.completed_at`.
Last Validation: 73 editor tests pass incl. 25 new C8.3 tests; review fixes in; B3/B4 shots; launch smoke.
Last Updated: 2026-11-17
