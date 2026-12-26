## 2026-12-26 | Check that a reminder is still there after the next refresh
**Bug:** "Remind me" set the first-run reminder, then the refresh that ran right after it cleared every reminder, including the new one. The screen said it was set.
**Rule:** when one path sets a local notification and another clears and rebuilds them, test both in order and read the pending list at the end. In the Simulator, read `PendingNotifications.plist`; demo mode returns a run dated now, so use `-RUNSMART_SCREENSHOT_MODE`.
**Also:** a refusal message stayed on screen after location was allowed in Settings. Unit tests missed it; walking refuse, allow, return in the Simulator showed it.

## 2026-12-25 | Never fill a missing number with a typical one

Today, the workout page and the step list showed 5:15 /km, "70-90 min" or "Level 14" when the plan had no such value. Runners read them as their own plan. A value that is unknown is nil in the model and gets no chip; a pace falls back to an effort in words. A number may be worked out only from that workout's own fields, and "45 min" or "8 x 400m" is not a distance to divide by. Test the unknown case for every workout kind.

## 2026-12-25: a new way into the app needs every retry checked (1.3.3 review)

- Opening offline (F01) let runners record runs with no connection. The upload after a run was tried once, so an unmatched run stayed on the phone. When a release opens a screen in a new state, list what each action there does when it fails and who tries again. `UnsentRuns` now does it on reconnect and foreground.
- Work started side by side must not read what the other writes. The run report read the plan while the same run was being marked done. Read shared input first, then start both.
- An ID made from rounded values is not unique. Two short runs shared one report.

## 2026-12-25 | A list of saved runs and a list of training runs are two lists

One filter (1 km, 8 min) served both history and plan maths, so a run the app had just saved vanished from Report. Show every run the runner saved here. Apply the training limits (`trainingRuns`) only where load, plans and widgets are worked out.

## 2026-12-25 | A dropped connection is not an empty account

A failed session or profile read looked the same as "no profile", so a set-up runner got the first setup question offline. Keep three answers apart: the server says yes, the server says no, the server did not answer. Only the second may open setup or clear anything.

## 2026-12-14 | Run history must read the server

A reinstall or second phone has no local copy of a saved run. Read owner-filtered server history inside the account pin, keep full local recordings first, and cache summaries separately. Test offline reads, deletion, UUID case, and an account change during the request. When localizing a distance, check every parser that feeds plan writes and guide targets.

## 2026-12-12 — Local history must be keyed by the signed-in account

`RunSmartLocalStore` kept runs, reports, hidden runs and routes under one key for the whole phone, and a normal sign-out kept them, so a second account saw the first account's runs (TestFlight 1.3.1 (57)). Any local store that holds one runner's data takes an account id and scopes its keys, like `TrainingThresholdStore`. Do not fix it by deleting on sign-out: that loses unsynced runs. When moving old unscoped rows, give them only to an owner you can prove (the session stored before the update); otherwise set them aside where no account reads them. Tests that reset store keys must go through `storageKey(_:)`, not the raw names.

## 2026-12-06 — An empty roster after a failed runs read is not a real zero

When Coach v2 keeps `updatedAt` after a runs read fails on first load, `rows` can stay empty. A pill that reads `rows.count` then says "Athletes · 0" while the screen says runs did not load. Hide the count until the load is honest: a true empty roster after a successful runs read may show zero; a failed runs read or a failed load with no rows must not.

## 2026-12-06 — Route coach pushes from live eligibility and wait for plan scope

A cold-launch push can arrive before a SwiftUI task copies the Coach Today flag into the router. Read the same live eligibility as the shell when routing the push. Use the same plan-setup guard for push and cached-row entry into athlete detail so group-plan delete confirmations describe their scope. A failed runs read can leave a nonempty roster without status rows. Show Retry instead of an empty-roster message.

## 2026-11-19 — LiveActivityIntent must compile into the app target

The Lock Screen Pause/Finish buttons were defined only in the widget extension target. iOS runs a `LiveActivityIntent` in the app's process, so the app never received the tap. Put Live Activity intents in `RunSmartShared/` (compiled into app and extension) and verify by tapping Pause in the simulator's expanded Dynamic Island, not only by unit tests.

## 2026-11-18 — Keep coach date conversion callable from the read service

The roster build failed because the read-service protocol is nonisolated and the new date locals called main-actor helpers. Mark pure date conversion and query payloads nonisolated and compile the actual app target before considering the RPC client ready.

## 2026-11-17 — Simulator signing fails on a file-provider path

`codesign` rejects a bundle that carries `com.apple.FinderInfo` with "resource fork, Finder information, or similar detritus not allowed". DerivedData under Documents picked up that attribute from the file provider. Put DerivedData on a local path such as `/tmp` and set `COPYFILE_DISABLE=1`. Do not disable simulator signing: an unsigned test host does not load the XCTest bundle.

## 2026-11-16 — Recover partial writes from persisted associations on upgrade

Replacing two legacy writes with one transaction does not by itself repair records that only received the first write. Exercise the upgrade from both possible partial states. When the run link persisted, use that exact owned association to recover actuals. A detached completion payload cannot identify the winning run.

## 2026-11-15 — Store adherence actuals with their run link in one transaction

Separate requests for workout completion and its run link let network failures or competing imports persist mismatched actuals. Future rule: when a UI requires an association to identify the source of stored metrics, write both in one owner-checked transaction and retry the exact pair and payload together.

## 2026-11-15 — Serialize local Xcode builds when storage is low

Two simultaneous worktree builds filled the data volume before tests ran. Check free space first. On a constrained host, run one build at a time with `COMPILATION_CACHE_ENABLE_CACHING=NO` and `INDEX_ENABLE_DATA_STORE=NO` for throwaway validation. Keep logs and test results when clearing generated build files.

## 2026-11-15 — Carry consent through auth and onboarding

An invite preview could outlive its signed-in account, and a new non-guest athlete lost the join intent at onboarding completion. Bind consent writes to the displayed invite and the originating authenticated user in the transaction. Verify the post-sign-in destination for both returning and first-time users. Use the database consent time for subsequent sharing rules.

## 2026-10-26 — Release gates must stop dependent commands

Run package verification and upload as separate tool calls, or use an explicit fail-fast shell. A failed assertion must prevent later upload commands from starting. Use `codesign -dvv` when checking Authority; `-dv` omits that field and can falsely reject valid distribution signing. Interrupted the premature upload preparation, corrected the check, verified the full IPA, then restarted the authorized upload.

## 2026-10-26 — Separate data changes from unfinished side effects

An unchanged provider snapshot can still have pending completion or upload work. Compare after preserving local derived fields, skip refresh side effects for unchanged data, and track unconfirmed uploads separately. Re-arm pending state only through explicit import staging; generic stale saves must preserve a confirmed state. Clear pending only when the confirmed payload still matches current stored provider data. Exercise the real local-store merge in regression tests, not only an in-memory callback. Compare Health timestamps at the whole-second precision actually persisted by the ISO8601 store; raw fractional timestamps otherwise cause perpetual false refreshes and rejected upload confirmations.

## 2026-10-25 — Verify normalized scheduler dates and sign simulator test hosts

`ScheduledWorkoutPlan` expands a year/month/day into complete Gregorian components. Whole-value DateComponents equality falsely rejected a successful schedule and would repeat updates. Compare the scheduled day fields and exercise the real wrapper in tests. Unsigned simulator builds launched without loading the XCTest bundle on this host; normal ad hoc simulator signing loaded and ran it. Do not treat a launched test-host app as evidence that assertions ran.

## 2026-10-25 — WorkoutKit module and isolation boundaries

WorkoutKit uses HealthKit types but does not re-export their enum cases; import both modules explicitly. Actor-isolated scheduler implementations cannot be constructed in a default argument; construct them inside the isolated initializer. Treat a failed workout-plan lookup differently from a successful nil association, and invalidate cached plan state around completion before processing batch imports.

## 2026-10-28 — Match the final consolidated geometry

Stored-run rematching precedes activity consolidation. A richer GPS-less Health copy can acquire the native run's GPS after that pass, so its canonical route match remains nil. Refresh the resolved canonical geometry before selecting saved-route actions; test the service with the richer imported copy, not only the original GPS record.

## 2026-10-26 — An EmptyView cannot start its own loader reliably

Visual QA reproduced no benchmark section even with a resolved GPS run: the loader's initial Group contained only EmptyView, so its task did not start. Use a stable container and visible loading state before attaching asynchronous loading. Service tests alone cannot prove SwiftUI lifecycle behavior; verify the reopened screen after save and relaunch. For persisted GPS fixtures, compare coordinates rather than fractional timestamps that the store intentionally serializes to whole seconds.

## 2026-10-26 — Verify the report flow against current main

Do not give navigation instructions from an older release checkout or treat a missing section in a screenshot as proof that GPS is missing. Read current main and the exact destination: a saved report can exist without its original run resolving, and an EmptyView can hide the whole feature. Preserve unavailable/loading states and test reopening, not only the immediate post-run screen.

## 2026-10-23: Anything read before an `await` is stale after it, and "save the whole run" is the bug

`upsertCompletedRunIfPossible` and `saveRouteMatch` saved a copy read before a network call, erasing effort, title, notes and the Strava id set meanwhile. After an await, re-read the stored run and change only the fields you own (`markRunSynced`, `saveRunKeepingLocalEdits`). The same review found the pattern in three other places: an auto-upload fired before the runner finished editing, a rate-limited refresh treated as a revoked token, and a failed Health query treated as "no workout yet". When a failure and a normal empty result look the same, make the failure its own value (nil, a distinct error code) and never act on it as if it were the empty case.

## 2026-10-23: A local-only field on RecordedRun is lost if any writer saves a stale copy

`updateRunRPE` saved the caller's copy of the run, so the post-run screen (holding a copy from before the Strava upload) would have erased `stravaActivityID` the moment the runner set an effort. Local-only fields (title, notes, Strava id) must be applied to the stored copy (`loadRuns().first { $0.id == run.id }`), as `updateRunDetails` does. `updateRunRPE` and `setStravaActivityID` now follow that rule.

## 2026-10-22: Any code that walks route points must respect `startsNewSegment`

Route matching summed straight-line distance across a pause break and resampled along it, so a pause walked or ridden off-route counted as route covered. Every consumer of `routePoints` (distance, splits, polylines, matching, elevation) treats a segment start as a break: no distance, no samples, no line across it. `SavedRoute.from(run:)` and `elevationGain(points:)` still sum altitude across breaks (not fixed yet).

## 2026-10-22: Starting a run must not run the recovered-run save through the new run's state

`startAcquiringLocation()` saves an unanswered recovered run, and `saveRecoveredRun()` cleared `activeWorkoutTitle`, wiping the title the Run tab had just set for the new run; the auto-saved run also skipped Health and processing. Saving a recovered run now leaves the new run's title alone and hands the run to `onRecoveredRunAutoSaved`. When two paths end a run (finish, auto-save), give both the same post-save tail.

## 2026-10-22: After merging two branches that fixed the same problem, keep one implementation

Release A and B each handled stale voice cues, map following and display-route thinning. Keep the side with tests, delete the other, and adapt only tests that asserted the deleted detail. Start paths must be compared after a merge: "Start anyway" (A) skipped B's start cue and auto-pause reset until both start paths were checked side by side.

## 2026-10-22 — Clamp device timestamps to the recording lifetime

Core Location fixes can be fresh yet older than the callback that started the run. Clamp automatically inferred pause starts to startedAt and resume durations to zero or greater. A delayed-fix fixture must distinguish fix time from callback time.

## 2026-10-22 — Auto-pause needs unfiltered stationary callbacks

A GPS distance filter can suppress the repeated stationary fixes that an eight-second stop detector needs. While automatic pausing is enabled, request distanceFilterNone during recording and automatic pauses; keep manual pauses low power. Test the recorder integration as well as the pure detector, including manual pauses and GPS gaps.

## 2026-10-21: A route fixture "offset" can run along the street, not beside it

`testRouteMatchingMarksNearbyNoisyRouteAsPossibleWithoutAttaching` shifted the run by equal latitude and longitude steps. On that diagonal route the shift was 87 m along the street and only 10.5 m to the side, so it was the same path, not a nearby one. Index-based shape matching could not tell the difference; coverage matching can. When a fixture means "a parallel street", offset it perpendicular to the route and check the sideways distance.

## 2026-10-21: A match stored at processing time goes stale when the reference set changes

Route matches were computed once per run against the routes that existed then, and never again. A route saved afterwards, including one saved from that same run, never collected its runs, so benchmarks stayed empty with no error. When a derived result depends on a set the user can grow (routes, benchmarks, goals), recompute it when that set changes, or compute it at read time. Before blaming a threshold, measure the real data against every gate: on the founder's two loop runs the 8% distance gate was not the only blocker; the index-sampled shape score (0.653 vs 0.74) also failed.

## 2026-10-17 — Build outside a stalled Documents file-coordination path

If xcodebuild produces no DerivedData or output and a process sample shows `NSFileCoordinator` blocked while opening the project, stop that invocation and build an exact source snapshot under `/private/tmp`. Verify source fingerprints, carry the intended resource changes, and record that the snapshot omits local secrets. Use exact identifiers from `simctl list runtimes` when creating a QA simulator.

## 2026-10-17 — Release privacy and metadata follow runtime behavior

When analytics identifies the authenticated account, declare product interaction as linked and include Analytics as a User ID purpose. Check both the bundled manifest and ASC answers; a valid plist does not prove accurate declarations. Compare parsed source and archived plist objects because Xcode can reserialize the resource without changing its meaning. Remove unavailable integrations from store promises when the in-app copy changes.

## 2026-09-05 — Name the measured window honestly

A 24-hour entry funnel is not D7 activation. Release age cannot establish per-user maturity. Keep product-specific contracts in their owning repo, use current person classification, and fail incomplete query responses rather than converting them to zero users.

# Lessons Memory

Review this file at the start of future tasks.

## Active Rules
- **An empty query result and "no users" are the same output, so never let a property name be a possible cause of it.** RunSmart registered `app_build` while Resumely registered `build_number` and the pinned contract named `build_number`. A contract query written once and pointed at both projects returned a correct answer for Resumely and an empty one for RunSmart — and at RunSmart's traffic, empty is also the *expected* answer. Two indistinguishable causes for one output is how a measurement stays broken for months. Fixed 2026-09-03 (WP-74 S2) by renaming to `build_number` rather than teaching the contract two names; the boundary date is recorded in `Analytics.buildIdentityProperties` and in the Builder OS contract note. When two systems must answer the same query, make the names identical, not the query tolerant.
- **Renaming a PostHog super property is two changes, not one: register the new key *and* `unregister` the old one.** Super properties are persisted on the device, and `register()` does not remove a key it no longer sets. Without the `unregister`, every install that ever ran the old code keeps emitting the old key frozen at whatever build it last saw — a value that never updates again. The stale form is strictly worse than the missing form, because it still splits and therefore still looks like data.
- **PostHog's own `$app_version`/`$app_build` are more reliable than a registered copy, and disagree with it at exactly the interesting moment.** Measured 2026-09-03 over 862 events: `$app_version` was present on 862, the registered `app_version` on 831. On `Application Updated`, 9 of 10 events carried the registered pair one release *behind* the `$`-prefixed pair on the same event, because the update fires inside `setup(config)` before the new build re-registers. Prefer `$app_version`/`$app_build` for install and update attribution; the registered pair remains necessary for anything the RunSmart wrapper does not send. This extends the 2026-07-20 lesson about `Application Installed` from "carries nothing" to "`Application Updated` carries the wrong thing".
- **The cheapest measurement check is `max(timestamp)` versus the store release timestamp.** On 2026-09-03 the 1.1.7 (32) cohort had 142 events and 2 persons and looked like a real read; its last event was seven hours *before* the release, so all of it was pre-release. Run the pre-release check before quoting any cohort. It is step 3 of the pinned contract and it is now step 3 of `scripts/measurement_contract.py`.
- **A SwiftUI `onAppear` does not prove a screen is visible when an app-level launch overlay is above it.** RunSmart mounts `SignInView` under `RunSmartLaunchView`, roughly 0.32 seconds before the overlay finishes fading. A “wall reached” event emitted from the wall's `onAppear` therefore arrives before `activation_first_frame_rendered` and overstates the user-visible boundary. Emit reachability from the shell's post-overlay resolved-screen boundary; keep view-local events for component lifecycle only.
- **Tests that assert localized date labels must set the locale they expect.** `testPlanWeeksGroupByCalendarWeekAndTotalDistance` expected English while the shared simulator/runtime language produced Hebrew, and it failed identically on the activation branch and untouched `origin/main`. A fixed English literal without a pinned locale is environment-dependent, not a stable regression gate.
- **An XcodeBuildMCP timeout can leave its `xcodebuild` process running after the tool call returns.** Check the process and DerivedData before retrying; never start a second build against the same DerivedData while the first is alive. For a cold Release simulator check on Apple silicon, set `ONLY_ACTIVE_ARCH=YES`/arm64 so Xcode does not spend release time compiling an unnecessary x86_64 slice. On 2026-07-26, the first 1.1.4 Release call timed out while its child kept compiling; the narrowed arm64 rerun completed successfully.
- **Read the built app's configuration key names before scripting a live service smoke.** The current RunSmart bundle uses `SUPABASE_PUBLISHABLE_KEY`; assuming legacy `SUPABASE_ANON_KEY` or `SUPABASE_KEY` produced a false failed request before the key list was inspected. Resolve the exact key name from the built `Info.plist`, then read only that value into a non-printed process variable.
- **A zero-duration XCTest abort with `malloc: pointer being freed was not allocated` is a test-host crash, not an assertion result.** Export the xcresult diagnostics, confirm the process died before assertions, and rerun the exact cases on a clean alternate simulator runtime before attributing it to app code. On 2026-07-26, four unrelated auth tests aborted this way on iOS 26.3 and all four passed on iOS 26.5 without a source change.
- **A bare `ASAuthorizationError` code 1000 with `has_underlying_error: false` is not diagnostic by itself.** Reproduced on a clean simulator 2026-07-26: with no Apple Account signed in, tapping Sign in with Apple makes iOS show its own account alert and dismissing it returns a bare code 1000, matching the shape seen in the failing production sessions. A restricted or managed account can produce the same shape, but Apple's `.unknown` case can also cover other failures, so do not infer one root cause from the code alone. First verify nonce, scopes, controller, entitlement, and service configuration; if those links are sound, stop expecting more instrumentation to recover an underlying cause Apple did not provide. Independently of the exact cause, a hard-gated app needs a non-Apple sign-in path so one opaque provider failure cannot lock the user out.
- **Never ship a single authentication path in front of a hard gate.** `RunSmartLiteAppShell` gated the whole app on Sign in with Apple, so a precondition the app cannot see or control locked users out of software they had already installed. Any sole auth method is a single point of failure; the wall needs a second door before it needs better copy.
- **Put auth flow logic in a testable seam, not in the SwiftUI view.** The old sign-in surface had no seam at all — the only testable thing was a static copy-mapping function — which is part of why a total lockout was invisible from inside the codebase. `EmailSignInModel` takes an injectable gateway so every branch (success, confirmation-required, failure, re-submit) is reachable without a network.
- **Verifying auth end-to-end in the simulator: two traps.** (1) macOS press-and-hold turns synthetic typing into the accent picker, so only the first character lands — use `xcrun simctl pbcopy <udid>` then Cmd+V instead of typing. (2) A `SecureField` with `.newPassword` shows an "Automatic Strong Password cover view text" overlay that swallows input; SwiftUI reuses the field when you switch modes, so dismiss and reopen the sheet to get a clean `.password` field.
- **Supabase auth rows written by hand need empty strings, not NULL.** Inserting a QA user directly into `auth.users` fails sign-in with `500: Database error querying schema` / `Scan error on column "confirmation_token": converting NULL to string is unsupported`. GoTrue scans `confirmation_token`, `recovery_token`, `email_change_token_new`, `email_change_token_current`, `email_change`, `phone_change`, `phone_change_token`, `reauthentication_token` into non-optional strings — set them all to `''`.
- **App Store Review traffic can look like real users and can fake an activation signal if you let it.** PostHog 171597 carries a sequence of short sessions with ascending but sometimes repeated build numbers, rotating device models, `$is_testflight = False`, and no completed sign-ins. On 2026-07-26, the combined release timing, build/session pattern, TestFlight status, and known submission context showed that all three "real non-founder devices failing sign-in" cited by a work packet were review traffic. A pre-release non-TestFlight build proves only that the session was not public App Store traffic; use the other context before attributing it to review. Cupertino geography is corroborating evidence, never a required discriminator: a genuine user can be in Cupertino and a reviewer can be elsewhere. Note this is the mirror image of the 2026-07-19 global lesson: over-aggressive exclusion *deletes* signal, and no exclusion *manufactures* it. Partition traffic into review / TestFlight / other and confirm the buckets reconcile to the daily person totals.
- **Archive verification and public App Store telemetry verification are separate checks.** The uploaded `.xcarchive` under `~/Library/Developer/Xcode/Archives/<date>/` is the upload input; Apple re-signs and thins the store-delivered IPA. Inspecting the archive and comparing its `POSTHOG_API_KEY` byte-for-byte against the intended project token settles the empty-key failure mode without printing the secret, but it does not prove the public artifact emitted. Telemetry evidence must be tied to the expected RunSmart bundle identifier, build number, and PostHog project; a matching review or public session then proves that build's pipeline, while a launch of the public App Store install closes the remaining archive-to-store gap. Before calling post-release silence an outage, compare it with the product's normal traffic rate and prior zero-activity days.
- Permission prompt analytics must share the prompt's concurrency boundary. Checking `.notDetermined` independently in two concurrent callers can emit two requests and contradictory denied/granted terminals for one system prompt; serialize one in-flight authorization task and emit exactly one outcome.
- A direct-call unit test does not prove lifecycle-event deduplication in the integrated SwiftUI/auth flow. Re-verify once-per-lifecycle guards through the actual re-mount and completion transition, then confirm the production session has one start and one terminal.
- Treat connected PostHog project settings as sensitive output: project reads can include configuration tokens, so never paste raw responses into task memory or reports. In a shared multi-product project, filter RunSmart reads by the native app namespace and selected fields; event-name or version-only matches can silently attribute another product's traffic to RunSmart. **The MCP server can also default to the wrong project entirely** — it opened on ResumeBuilder (270848) on 2026-07-22 and returned that product's taxonomy for a RunSmart query; confirm the active project is Running coach (171597) before trusting any read.
- Before archiving, verify the built `.app`'s `Info.plist` carries the intended `CFBundleVersion` **and** a non-empty `POSTHOG_API_KEY`. `RunSmartSecrets.xcconfig` is gitignored, so a checkout without it builds and archives successfully while emitting zero analytics — indistinguishable from broken instrumentation once the build is public.
- Do not conclude a string is missing from a compiled binary because `strings` cannot find it. Swift stores literals of **15 UTF-8 bytes or fewer inline** (small-string optimization), so short event names like `sign_in_failed` (14) and `app_launched` (12) never reach the string table while longer ones do. Verify short identifiers with a runtime assertion instead.

- **Passing a secrets xcconfig with `xcodebuild -xcconfig` prints its resolved values in the build preamble.** Observed during the 1.1.2 archive: Xcode echoed the configured analytics key before compilation. Future rule: do not pass a secrets-only file through the command-line `-xcconfig` flag when logs are captured; place the gitignored file at the project's optional include path and run the archive with filtered output, verifying only that the archived plist value is non-empty.

- **A fresh worktree has no `RunSmartSecrets.xcconfig`, and the resulting build emits zero analytics without failing.** `RunSmartConfig.xcconfig` commits `POSTHOG_API_KEY` as empty and pulls the real value via `#include? "RunSmartSecrets.xcconfig"`, which is gitignored and therefore absent from any new worktree. The build succeeds, but `setupAnalyticsIfNeeded` bails at the `!token.isEmpty` guard and PostHog is never initialized — a silent no-op that looks exactly like a broken instrumentation change. Observed 2026-07-20 while device-verifying WP-51; caught before launch by checking the built `Info.plist` for a resolved key rather than assuming. **Before any analytics device test from a worktree:** copy `RunSmartSecrets.xcconfig` from the primary checkout, then verify the built `.app/Info.plist` has a non-empty `POSTHOG_API_KEY`.
- **The unit-test host is a real app launch, and it sent test fixtures to live PostHog.** Once `RunSmartConfig.xcconfig` committed a usable key, every `xcodebuild test` started PostHog inside the host app, and tests that drive `PlanGenerationStore` or the sign-in models emitted real-looking events. On 2026-10-29 that was 22 of 27 `sign_in_failed` and 22 of 23 `plan_generation_failed` over 30 days, and it made Gate A read as runners failing when none had. Rule: analytics setup goes through `Analytics.startupCredentials`, which returns nil when `XCTestConfigurationFilePath` (or a sibling XCTest variable) is set; tests that need events inject a spy into `Analytics.shared`. Before reading any failure funnel, split by `$is_emulator` first.
- **PostHog `Application Installed` / `Application Updated` can never carry super properties.** They fire inside `PostHogSDK.shared.setup(config)`, which returns before any following `register()` call, so build identity cannot attach. Confirmed empirically 2026-07-20 (7/7 and 5/5 untagged). `register()` before `setup()` is a documented no-op, so the only fixes are capturing those events manually afterwards or splitting installs by first-seen `app_launched`. Relevant whenever install counts need splitting by build.
- **A silent `git checkout` failure in a worktree produces a convincing false green.** `git checkout <branch>` fails if that branch is already checked out in another worktree (`fatal: '<branch>' is already used by worktree at ...`). Inside an `&&`/`||` chain the failure is swallowed, the build proceeds against whatever HEAD actually is, and the suite passes — against the wrong tree. Observed 2026-07-20 validating PR #105: the run reported a clean 313/313 while testing `main`, not the PR. Before trusting any validation run: assert `git log --oneline -1` is the intended commit, grep the working tree for a symbol the change introduces, and confirm the **new tests exist by name** in the xcresult bundle. Never infer correctness from a pass count alone — 313 and 317 both look green. To test a branch already checked out elsewhere, use `git checkout --detach origin/<branch>`.
- **Do not merge an old PR that touches `tasks/progress.md`.** Task-memory files are prepend-heavy and rewritten every session, so any PR older than a few days carries a frozen snapshot that will revert live state on merge. Observed 2026-07-20: #96 and #87 both carried 1.0.9-era `progress.md`, and it was #87's *only* merge conflict. Salvage the real content (docs, code) onto a fresh branch off `main` and drop the task-memory hunks, then close the original with a pointer to the replacement.
- Never let a UI-state observer double as the analytics emitter for a lifecycle funnel. `PlanGenerationStore` emitted `plan_generation_succeeded`/`failed` from every terminal state transition, so two notifications arriving back to back produced a contradictory pair 19ms apart (six of them on device `0efa0d1b`) and one of every pair was false. Rule: a terminal funnel event must be matched to an observed start and must consume it, so unmatched or duplicate terminal signals emit nothing and the numerator can never exceed the denominator.
- Do not trust SwiftUI `$screen` autocapture to identify a screen: it emits the same generic `UIHostingController<...>` string for every screen in this app. Any event whose analysis depends on which screen it came from must carry an explicit `screen` property.
- Before accepting a test that pins a bug fix, re-run it against the pre-fix implementation and confirm it fails. A test written after the fix can pass for reasons unrelated to the defect.
- Keep a decision metric's terminal-event numerator independent of diagnostic intermediate events; report a fully ordered funnel separately so telemetry gaps or alternate valid routes cannot erase real activation.
- In PostHog verification queries, never select the whole `properties.$set` object; it can include enriched geographic/system data. Select only the required nested key, such as `properties.$set.onboarding_completed_at`.
- In PostHog HogQL, do not use `sequenceMatch` for ordered funnels; use `windowFunnel` with `toDateTime(timestamp)`, and use `countIf` instead of nullable-left-join assumptions because missing joined rows can carry defaults.
- Keep `AGENTS.md`, `CLAUDE.md`, and `CODEX.md` as routers, not manuals.
- Load only the files needed for the current workflow.
- Use app-repo `tasks/todo.md`, `tasks/lessons.md`, and `tasks/session-log.md` as the single source of truth; outer wrapper status files should only point here.
- A branch name, dirty diff, or QA artifact is not authoritative work-packet status; read the canonical packet and follow the user's stated story boundary before declaring work started or blocked.
- For Xcode validation, prefer quiet/filtered logs because build settings can echo xcconfig-backed service keys; never paste raw build setting output into task memory or final reports.
- Do not assume the project is already a clean RunSmart app; verify whether files still use resume-builder names.
- Do not change app feature code when the task is to install or update the operating layer only.
- Before TestFlight claims, verify signing, bundle id, archive status, permissions, privacy strings, and smoke tests.
- When a workspace contains nested git repositories or nested Xcode projects, explicitly state which root is the GitHub repo and write committed docs relative to that root.
- If an approved spec exists only in conversation, create a repo-tracked spec/story artifact before changing SwiftUI navigation or app code.
- When validating integration readiness docs, explicitly check for platform terms users care about, such as HealthKit, not only friendlier product names like Apple Health.
- If validation exposes an unrelated pre-existing test failure, record the exact failure and do not fold the fix into the current story unless the story owns that area.
- When optimization flow tests exercise scanned-resume behavior, provide both `resumeId` and `jobDescriptionId`; pasted job text alone is no longer enough.
- Do not preserve ResumeBuilder-era flows in the RunSmart shell unless the user explicitly asks; remove visible resume/job/ATS/design/application entry points from RunSmart surfaces.
- Before opening Xcode, prefer the RunSmart-named project/workspace and verify it has a readable `project.pbxproj`; if it is broken, state that clearly and open the closest buildable project only as a fallback.
- For route matching tests, keep possible-match fixtures close enough to represent GPS noise or small deviations; far parallel routes should remain no-match.
- For local-calendar month boundary tests, construct dates with the test `Calendar` and `DateComponents`; do not use opaque epoch constants.
- If a simulator XCTest run stalls during launch, stop it, record the exact launch error, and keep the completed build as separate validation instead of claiming a test pass.
- If focused XCTest builds but fails at simulator install/launch with CoreSimulator error 405 and NSMach -308, treat it as simulator infrastructure failure and rely on build-for-testing plus app build until the simulator is reset.
- For physical-device QA, confirm the device is unlocked and capture starting battery percentage before attempting app launch; build/install success is not launch, outdoor, background, or battery evidence.
- Do not put awaited fallback calls inside nil-coalescing expressions; branch explicitly before `await` because `??` uses a synchronous autoclosure.
- Route discovery controls must connect to service behavior or clearly present as unavailable; do not ship decorative filters that leave results unchanged.
- For RunSmart Supabase Edge Functions, use `SupabaseManager.functionsBaseURL` and the current Supabase publishable key; do not route app-native Coach features through stale ResumeBuilder `BackendConfig.apiBaseURL`.
- Before copying local API secrets into the iOS workspace, add env file patterns to both wrapper and app `.gitignore`; never print secret values in logs or task memory.
- After adding owner-scoped Supabase RLS policies, inspect and remove older broad authenticated policies on the same tables; permissive policies combine with restrictive-looking policies and can still expose rows.
- Raw connected-service activities must go through the same mapper, hidden-run, fragment, and consolidation rules before display that they use before persistence.
- Redact personal device names, UDIDs, CoreDevice identifiers, emails, team IDs, and local absolute paths before committing task memory or QA evidence.
- When asserting JSON key sets from `Dictionary<String, Any>`, materialize optional keys explicitly before building a `Set`; avoid overload-prone `String.init` mapping.
- Do not run multiple Xcode builds against the same DerivedData concurrently; build database locks are false failures, so run validation sequentially unless separate DerivedData paths are configured.
- When adding optional behavior to a shared service protocol, provide default extension fallbacks or update every test double in the same pass before validation.
- Before App Store readiness claims, inspect the built archive bundle for display name, encryption declaration, bundled diagnostics, dSYMs, entitlements, and distribution-only signing; source checks alone are not enough.
- In this Xcode folder-synchronized project, untracked Swift files inside `IOS RunSmart app/` can still compile; before release, inspect and clean untracked source under the synced app root, not only tracked project references.
- For plan/workout date-only strings, format and compare with the user's local calendar/timezone; do not normalize date-only schedule values through UTC during Today matching.
- Treat low stress as healthy or neutral in recovery classifiers; only high or elevated stress should contribute to low-recovery decisions.
- After Sign in with Apple, do not ask users to type name or email; use AuthenticationServices-provided values when available and an internal fallback when they are not.
- Onboarding aha moments must not auto-skip from stale `user_aha_moments` rows when the same Apple auth uid returns after account deletion; always show the onboarding container and reset onboarding moments on delete.
- Garmin OAuth on iOS must use the registered `runsmart://` callback scheme with `ASWebAuthenticationSession`, then poll `garmin_connections` until connected before returning success.
- Before applying RLS or index migrations, inspect the live relation type in `pg_class`; views need `security_invoker` and protection on underlying tables, not table RLS or direct indexes.
- With XcodeBuildMCP build tools, set DerivedData through session defaults or omit it; do not pass `-derivedDataPath` in `extraArgs` unless the tool is not already supplying one.
- Before recording an App Store validation command as executable, verify the installed `xcodebuild` supports the flags; for this environment, `-validate-for-store` is not a supported CLI option, so use archive/export inspection locally and leave Organizer/ASC validation to founder-gated tooling.
- If App Store Connect says a pre-release train is closed for new submissions, bump `MARKETING_VERSION` to the next train and re-archive; changing only `CURRENT_PROJECT_VERSION` cannot reopen a closed approved marketing version.
- For Garmin submission evidence, visually verify each required screenshot against the exact rejected requirement; source support for `device_name` is not enough when legacy activity rows can lack it and need connection-level fallback.
- A `RunRecorder` phase-reset test that relies on the test host's `.notDetermined` authorization masks the device zombie-recorder bug: `updatePhaseForAuthorization()` resets `.recording`→`.idle` under `.notDetermined` but leaves it stuck under `.authorizedWhenInUse`. Inject authorization via `authorizationStatusProvider` and assert the authorized-path phase transition, or the test passes on CI while the bug ships.
- Post-run recorder teardown (`finish()`/`discard()`) must call `resolveTerminalPhase()` (always exits `.recording`/`.paused`), never `updatePhaseForAuthorization()` (guarded, no-op mid-run); the auth-change callback must keep using `updatePhaseForAuthorization()` so a mid-run permission change never yanks an active run to `.ready`.
- `RunRecorder`'s `CLLocationManager(_:didFailWithError:)` must only stop an active run for an explicit `.denied` `CLError`; every other failure (notably `kCLErrorLocationUnknown`) is transient per Apple's docs and must not silently abort a `.recording`/`.paused` run. Clear `lastErrorMessage` on the next accepted location so the GPS pill doesn't stick on stale error copy after signal recovers.
- `LiveRunView`'s bottom control row must never exceed 3 buttons: `prominent(112) + 78 + 78 + spacing/padding` already reaches ~340pt, and a 4th 78pt button plus its spacing pushes past both iPhone SE (375pt) and iPhone 17 (402pt) widths. When adding a state-dependent action (e.g. Discard-while-paused), swap it in place of an inert action for that state rather than appending a 4th button.
- Local simulator location-authorization state persists across test runs (real `CLLocationManager` instances, not mocked) and can drift from `.notDetermined` to `.authorizedWhenInUse` on a given Mac, which changes which branch of `updatePhaseForAuthorization()`-style guards executes. A phase-reset test that only exercises the `.notDetermined` path can silently mask a real device bug; verified 2026-07-08 that `testRunRecorderDiscardResetsCurrentWorkoutWithoutSaving` now fails on unmodified `main` in this environment because the simulator has real authorization granted — corroborates WP-37 S1's root cause independent of that story's own analysis. Inject authorization via a seam (`authorizationStatusProvider`) so tests exercise both branches explicitly rather than relying on whatever state the local simulator happens to be in.
- Never derive per-segment display data (splits, laps, intervals) from a run's *aggregate* stat (`averagePaceSecondsPerKm`) plus an arbitrary formula — that's fabrication even if it "looks plausible." A `max(1, ...)` guard forcing at least one entry is a second, subtler fabrication (a sub-1km run gets a fake "km 1" split). Derive per-segment data from the actual per-point GPS timestamps/distances, and let the segment legitimately not exist (empty state) when the recorded data doesn't support it — see `RunRecorder.kilometerSplits(from:)`.
- On this environment's iOS 26 simulator, SwiftUI `confirmationDialog` renders only the destructive/primary action button and silently drops any `role: .cancel` button — device-confirmed via zoomed screenshot, not a hypothesis. `.alert` with the identical copy/roles/actions reliably renders both buttons. Prefer `.alert` over `confirmationDialog` for any destructive confirmation with a cancel path until this is fixed upstream.
- A `GeometryReader` + non-scrolling `VStack` with fixed-height-floor panels (e.g. `.frame(height: max(174, min(218, proxy.size.height * 0.25)))`) has no scroll fallback and can silently clip trailing content (button labels) on short screens (iPhone SE, 667pt) even though it renders fine on taller phones. Wrap in `ScrollView` and change the inner frame from `maxHeight: .infinity` to `minHeight: proxy.size.height` — this preserves the existing bottom-pinned layout (via `Spacer(minLength: 0)`) on tall screens while making short screens scroll instead of clip.
- SwiftUI Map `Annotation` titles render as visible map labels. For live runner/current-position indicators, use an unlabeled annotation and put the meaning in the surrounding UI or accessibility surface; otherwise replacing a wrong "Finish" marker with a visible "Current position" label still violates the plain-dot intent.
- Post-run controls that ask for subjective user input must either persist that input to the saved run or start in a clearly unset state and remain non-authoritative; never preselect a fake value that is silently discarded. When validating accelerated demo-mode runs, make sure the QA service path can surface locally saved runs in history without weakening production visibility filters.
- Pre-run previews must not claim live GPS unless they are backed by real location/map data. Decorative route sketches should be labeled as sketches, and short-screen reachability must be verified by scrolling on iPhone SE as well as checking the first viewport on larger phones.
- QA launch modes for date-sensitive policies must inject the trigger signal explicitly; a fixture that only happens to contain a missed workout on certain weekdays makes the same launch command nondeterministic across calendar boundaries.
- When downgrading a structured hard workout to an easy run, clear target pace and workout structure and replace repetition labels such as `8 x 400m`; changing only kind/title can produce a contradictory and unsafe prescription.
- **Schema SQL in a code comment is not a migration.** `RouteRepository.swift` shipped with its CREATE TABLE statements as a comment ("run in the dashboard"); the tables were never created, every remote fetch failed, and the client's graceful local fallback made cloud persistence a silent no-op for the feature's entire life — users lost saved routes/benchmarks on reinstall with zero errors surfaced. When a client reads a table, verify the table exists in the live schema (`information_schema.tables`) and keep the DDL as a tracked migration file, not prose.
- **A SwiftUI `Button` nested inside another `Button` silently does not work.** The route card's "Details" control was declared inside the card's selection `Button`; the tap resolved to a button in the accessibility tree but fired nothing, and the outer `.accessibilityElement(children: .combine)` additionally hid it from VoiceOver. Device-confirmed both before (dead tap) and after (opens route detail). Render secondary actions as **siblings** in a `ZStack` overlay, never nested — and treat "the tap registers but nothing happens" as a nesting smell before hunting the action's body.
- **RLS `WITH CHECK (user_id = auth.uid())` does not constrain what a row *points at*.** A child table whose FK only requires the referenced row to exist lets an authenticated user reference another user's row while passing RLS with their own `user_id`. Enforce ownership with a composite FK (`(child_fk, user_id) REFERENCES parent(id, user_id)`), which needs a `UNIQUE (id, user_id)` on the parent. Verify it by *attempting* the cross-user insert and asserting rejection; a structural constraint listing does not prove enforcement.
- **After a red-check that rebuilds from a stashed tree, DerivedData Products holds the pre-fix binary.** Installing the app from Products after running tests against stashed HEAD silently installs the wrong build — the fixed behavior "stops working" for no visible reason (hit 2026-07-23: `-OPEN_SECONDARY routeCreator` went dead because the installed parse() predated the hook). Rebuild from the working tree before any simulator smoke that follows a stash/checkout validation cycle.

- During GPS acquisition, `kCLErrorLocationUnknown` is the normal "no signal yet" answer, not a failure. `RunRecorder.locationManager(_:didFailWithError:)` used to set `.failed` on it, which dropped the runner out of `.acquiringLocation` and hid Cancel and "Start anyway". Only an explicit denial ends the search; verified in the simulator with location cleared (2026-10-22).

## Lesson Log

### 2026-07-19 - Adaptive Coach Device QA Exposed Calendar And Prescription Drift
Trigger: The same Adaptive Coach QA launch arguments that showed the card on July 18 showed no card on July 19 because the local week rolled over. After making the QA trigger deterministic, the physical Review screen proposed `Easy Run · 8 x 400m` because the fallback changed workout identity but retained interval prescription fields.

Lesson: QA entry points must create their required policy state directly rather than borrowing incidental calendar state. Workout downgrades are semantic transformations, not label changes; every attached prescription field must agree with the new workout.

Future rule: Inject an explicit QA-only signal for date-sensitive triggers, test it without any weekly workouts, and regression-test the user-visible before/after prescription when changing workout kind.

### 2026-07-10 - Branch State Is Not Work-Packet Status (WP-40 correction)
Trigger: WP-40 was initially treated as in-progress because the checkout was on `claude/wp40-healthkit-activation` with matching dirty files and screenshots, but the canonical packet still said Not Started and the user explicitly directed execution.

Lesson: Workspace evidence can be partial, stale, or abandoned. It is useful implementation context, but it does not override the canonical packet or the user's current instruction.

Future rule: Read the named work packet first, lock exactly one story, then classify dirty matching files as partial work to preserve and audit—never as proof that the story is already active or blocked.

### 2026-07-08 - Zombie Recorder: Phase Never Reset After Finish/Discard (WP-37 S1)
Trigger: Fable run-recording audit found that after Save/View Report/Delete, the Run tab renders a frozen "Recording" zombie screen (no Start button, tab bar hidden, only escape is killing the app); ships in 1.0.7 (21).

Lesson: `RunRecorder.finish()` and `discard()` delegated the post-run phase reset to `updatePhaseForAuthorization()`, whose authorized branch only resets phase when it is `.idle/.requestingPermission/.denied/.failed` — never `.recording/.paused`. On a device (`.authorizedWhenInUse`) the phase stuck; the existing discard test passed only because the test host is `.notDetermined` (which does reset to `.idle`), masking the device bug.

Future rule: For terminal state-machine transitions, do not reuse an authorization-normalizer whose guards were written for a different call site. Add a dedicated resolver (`resolveTerminalPhase()`) that unconditionally exits the live state, keep the guarded normalizer for auth-change callbacks, and unit-test the authorized path via an injected authorization seam plus a red-state check (reintroduce the bug, confirm the test fails).

### 2026-07-08 - Transient GPS Errors Must Not Abort An Active Run (WP-37 S2)
Trigger: Fable run-recording audit found `locationManager(_:didFailWithError:)` set `phase = .failed` on any CoreLocation error while recording, silently kicking an active run back to PreRun on a momentary GPS hiccup with no save.

Lesson: Apple documents `kCLErrorLocationUnknown` as transient. Treating every location error the same as an explicit permission denial destroys in-progress work for a class of failure that resolves itself within seconds.

Future rule: While `.recording`/`.paused`, only stop the run for an explicit `CLError.denied`; treat every other location error as transient (keep recording, surface degraded-GPS copy via `lastErrorMessage`, clear that message on the next accepted location). Corroborating finding from this same validation pass: this Mac's iPhone 17 simulator has drifted to real `.authorizedWhenInUse` location authorization, which reproduced WP-37 S1's zombie-phase bug live on unmodified `main` — confirming simulator authorization state, not just test design, can silently mask or reveal these device bugs across sessions.

### 2026-07-08 - Finish/Discard Dialogs Had No Visible Cancel Button; iPhone SE Clipped Control-Row Labels (WP-37 S4 + SE follow-up)
Trigger: Fable run-recording audit plus device-QA smoke test found `RunTabView`'s Finish and Discard `confirmationDialog`s rendered with only the destructive/primary button visible on iOS 26 — no "Keep Workout"/"Keep Recording" button, leaving a mid-run mis-tap with only an undiscoverable tap-outside escape hatch. The same smoke pass found `LiveRunView`'s control-row button labels ("Pause"/"Finish"/"Coach", "Resume"/"Finish"/"Discard") clipped off-screen on iPhone SE (375×667pt): the non-scrolling `GeometryReader`+`VStack` with fixed-height-floor panels left less vertical room than the row needed, with no scroll fallback.

Lesson: `confirmationDialog` silently dropping `role: .cancel` buttons is an iOS 26 simulator/runtime quirk, not a code bug — the SwiftUI declaration was correct. Fixed height floors on the metric/preview panels above the button row assumed every supported screen had enough vertical space; nothing degraded gracefully when that assumption broke on the shortest supported device.

Future rule: Prefer `.alert` over `confirmationDialog` for destructive confirmations with a cancel path on this codebase until Apple fixes the rendering bug (same copy/roles/actions carry over unchanged). For any non-scrolling `GeometryReader`+`VStack` layout with height-floor panels, wrap in `ScrollView` with `minHeight: proxy.size.height` (not `maxHeight: .infinity`) on the inner frame so short screens scroll instead of clipping, while tall screens keep the existing bottom-pinned layout via `Spacer(minLength: 0)`. Verify both dialog rendering and label visibility on both iPhone 17 and iPhone SE simulators, not just the default destination.

### 2026-07-08 - SwiftUI Map Annotation Titles Are Visible Labels (WP-37 S6)
Trigger: While fixing the live map's wrong red "Finish" flag, the first pass replaced it with an `Annotation("Current position", ...)` dot. The red Finish marker was gone, but the map rendered visible "Current position" text under the dot, which was still not the requested plain live-position indicator.

Lesson: SwiftUI Map annotation titles are display text, not just accessibility metadata. Using a descriptive title can accidentally add another map label and turn a visual trust fix into a different kind of clutter.

Future rule: For live/current-position dots in `RouteMapView`, keep the annotation title empty unless product explicitly wants a visible label. Verify map-label changes with screenshots, not just accessibility snapshots, because the rendered map content is the acceptance surface.

### 2026-07-08 - RPE Selectors Must Persist Or Stay Unset (WP-37 S7)
Trigger: The post-run summary preselected "How did that feel?" at 6/10 and then threw the value away on save, so a runner could reasonably believe RunSmart had stored a rating that did not exist.

Lesson: A preselected subjective rating is a product claim, not a harmless default. If the saved model and history/report surfaces do not carry that value, the control teaches users not to trust the run summary.

Future rule: For any post-run subjective control, wire persistence and a visible readback in the saved run before shipping; otherwise start from an explicit unset state or remove the control. For simulator runs compressed by `-RUNSMART_DEMO_MODE`, keep production filtering intact and expose local recorded runs only through the demo service path so history persistence can still be QAed.

### 2026-07-08 - PreRun Preview Copy Must Match Data Reality (WP-37 S8)
Trigger: `PreRunView` labeled a decorative `RunSmartRoutePreview` as `GPS preview`, while the same non-scrolling layout could keep the real Last Run card out of reach on iPhone SE.

Lesson: Sensor-language copy ("GPS preview") reads like live data, even when the implementation is only a stylized sketch. Pairing that with unreachable real history reverses the trust hierarchy: fake-looking-live content is prominent, real content is hidden.

Future rule: Do not label decorative route art as GPS/current-location/map preview unless it is backed by real location data. Use a scrollable short-screen fallback for PreRun-style stacks and verify both first-viewport copy and scroll reachability on iPhone 17 plus iPhone SE.

### 2026-06-30 - Garmin Evidence Needs Row-Level Visual Verification
Trigger: Live `1.0.5 (18)` screenshots showed Recovery/Wellness with `Garmin Forerunner 965`, but Report/Run Report still displayed bare `Garmin` because individual activity rows lacked `device_name`.

Lesson: Passing code paths for new Garmin imports do not guarantee submission screenshots are compliant when legacy or cached rows omit attribution fields.

Future rule: For Garmin submission evidence, visually verify each required screenshot against the exact rejected requirement; source support for `device_name` is not enough when legacy activity rows can lack it and need connection-level fallback.

### 2026-06-29 - Closed ASC Release Train Requires Marketing Version Bump
Trigger: Founder archive upload for build 18 failed because App Store Connect rejected `CFBundleShortVersionString = 1.0.4`; the previously approved `1.0.4` train is closed for new build submissions.

Lesson: A build-number bump is not enough once Apple has approved/released that marketing version. New upload attempts must move to the next marketing version train.

Future rule: If App Store Connect says a pre-release train is closed for new submissions, bump `MARKETING_VERSION` to the next train and re-archive; changing only `CURRENT_PROJECT_VERSION` cannot reopen a closed approved marketing version.

### 2026-06-26 - xcodebuild Store Validation Flag Is Not Portable
Trigger: The build-18 Garmin plan asked Codex to rerun `xcodebuild ... -validate-for-store`, but the installed `xcodebuild` rejected `-validate-for-store` as an invalid option.

Lesson: Release plans can preserve shorthand from Xcode Organizer or older/local tooling that is not actually executable in the current CLI.

Future rule: Before recording an App Store validation command as executable, verify the installed `xcodebuild` supports the flags; for this environment, `-validate-for-store` is not a supported CLI option, so use archive/export inspection locally and leave Organizer/ASC validation to founder-gated tooling.

### 2026-06-17 - Filter Xcode Build Logs Around Secrets
Trigger: A Release `xcodebuild` validation emitted expanded build settings, including service configuration values, in raw terminal output.

Lesson: Xcode build logs can expose xcconfig-backed values even when source files are clean.

Future rule: For Xcode validation, prefer quiet/filtered logs because build settings can echo xcconfig-backed service keys; never paste raw build setting output into task memory or final reports.

### 2026-06-16 - Avoid Duplicate DerivedData Arguments In XcodeBuildMCP
Trigger: A simulator compile for the Sign in with Apple demo failed immediately because `-derivedDataPath` was passed through `build_sim.extraArgs` while XcodeBuildMCP already supplied its own DerivedData argument.

Lesson: XcodeBuildMCP may manage DerivedData internally, so adding another `-derivedDataPath` through `extraArgs` can create a false build failure unrelated to app source.

Future rule: With XcodeBuildMCP build tools, set DerivedData through session defaults or omit it; do not pass `-derivedDataPath` in `extraArgs` unless the tool is not already supplying one.

### 2026-06-14 - SIWA Smoke Needs Apple-Auth-Capable Simulator Or Device
Trigger: Final build 14 smoke reached the fresh Sign in with Apple screen, but tapping SIWA on the local simulator returned `ASAuthorizationError 1000`, blocking the delete-account and register-again path.

Lesson: Source/build/archive checks cannot substitute for the Apple review account-cycle smoke when the rejection risk is auth/onboarding behavior.

Future rule: Before promising App Store resubmission readiness for SIWA/delete-account fixes, run the account-cycle smoke on a simulator signed into Apple ID or an Apple-auth-capable physical device. If SIWA returns authorization error 1000, report the live smoke as blocked and do not green-light archive/upload solely from static checks.

### 2026-06-12 - xcconfig URLs Must Escape Double Slashes
Trigger: Build 14 smoke test crashed at `SupabaseClient.init` because the built app had `SUPABASE_URL = https:` instead of the full Supabase host.

Lesson: In `.xcconfig`, `//` starts a comment, so `SUPABASE_URL = https://...` silently truncates to `https:` and the app fatals on launch.

Future rule: Never put raw `https://` values in xcconfig. Use `https:/$()/host/path` or keep full URLs in `Info.plist` literals. After changing xcconfig secrets, verify the built app `Info.plist` contains the full `SUPABASE_URL` before archiving.

### 2026-06-12 - Inspect Supabase Relation Types Before RLS
Trigger: The Garmin RLS migration assumed `garmin_activity_points` was a table, but production has it as a view over `garmin_activities.telemetry_json`, so `ALTER TABLE ... ENABLE ROW LEVEL SECURITY` failed.

Lesson: Live Supabase schemas can drift from migration assumptions. For views, RLS belongs on the underlying tables and the view should run with invoker security when exposed to authenticated clients.

Future rule: Before applying RLS or index migrations, inspect `pg_class.relkind` and existing view definitions. Use `ALTER VIEW ... SET (security_invoker = true)` for exposed owner-scoped views, and index the underlying base tables instead of the view.

### 2026-06-12 - Keep WellnessTrendMapper When Extracting Garmin Helpers
Trigger: Phase 4.2 added `GarminDistanceBucket` but closed the enum before `WellnessTrendMapper`, leaving orphaned static methods and a compile failure.

Lesson: When adding a new type mid-file, verify the following enum/struct still has its opening brace; run `xcodebuild` before marking cleanup done.

Future rule: After editing `GarminMappers.swift`, confirm both `GarminDistanceBucket` and `WellnessTrendMapper` compile; parallel route loads in `GarminImportProcessor` need `@escaping RoutePointLoader`.

### 2026-06-12 - Hybrid auth_user_id Identity For iOS + Web Profiles
Trigger: Code review found hashed challenge `user_id`, unscoped Garmin GPS reads, and UUID profile run-sync failures.

Lesson: Treat `auth_user_id` as canonical for enrollments, RLS, and new writes; keep legacy numeric `profiles.id` only where gateway or bigint FKs still require it.

Future rule: Resolve identity via `RunSmartIdentity` / `TrainingPlanRepository.identity(authUserID:)`; never synthesize enrollment IDs from UUID hashes; scope Garmin route queries by `(auth_user_id, activity_id)`; coordinate Garmin gateway `authUserId` support before claiming UUID-only connect works.

### 2026-06-11 - Re-onboarding Must Replay Aha Moments And Garmin Needs App Callback
Trigger: Smoke test after delete account + Sign in with Apple showed no onboarding aha moments, and Garmin OAuth finished in Safari without updating iOS connection state.

Lesson: `OnboardingAhaMomentsContainer` skipped both moments when `user_aha_moments` still had rows for the unchanged auth uid. Garmin used `callbackURLScheme: nil` with an https redirect, so the auth session never returned to the app.

Future rule: Do not gate onboarding aha moments on prior `hasFired` state; reset onboarding moments during account deletion. Use `runsmart://garmin/callback`, set `callbackURLScheme: "runsmart"`, and poll Supabase for `garmin_connections.status == connected`.

### 2026-06-08 - Sign In With Apple Must Not Be Followed By Name Or Email Collection
Trigger: Apple rejected RunSmart 1.0.1 build 11 under Guideline 4 because the app requested name/email after Sign in with Apple.

Lesson: Requesting `.fullName` and `.email` through AuthenticationServices is fine, but showing a post-auth onboarding name or email field can be treated as requiring information Apple already provides.

Future rule: For Sign in with Apple flows, capture `ASAuthorizationAppleIDCredential.fullName` and `email` when Apple returns them, seed the profile internally, and use an internal display-name fallback instead of asking the user for name or email during onboarding.

### 2026-06-07 - App Review Needs API Names In Visible UI
Trigger: Apple rejected RunSmart 1.0.1 build 9 under Guideline 2.5.1 because HealthKit/CareKit functionality was not clearly identified in the app UI.

Lesson: Permission strings, App Store copy, and friendly Apple Health wording are not enough when the binary includes HealthKit. The app UI itself needs explicit HealthKit functionality disclosure near the connection flow.

Future rule: Before resubmitting any HealthKit build, verify visible UI names HealthKit and states what is read and written; if CareKit is not used, confirm no CareKit imports, entitlements, or claims remain.

### 2026-06-04 - Distribution Keychain Access Blocks Export
Trigger: App Store export for RunSmart 1.0.1 build 9 reached the Apple Distribution identity but `codesign` blocked in Security/keychain signing and no IPA was produced.

Lesson: A valid Apple Distribution identity is not enough for unattended release export if the private key still requires a macOS keychain approval prompt.

Future rule: Before a release-day upload, run a tiny distribution-signing/export check or pre-authorize the Apple Distribution key for Apple tool access, then archive/export.

### 2026-05-20 - Date-Only Plan Matching Must Use User-Local Days
Trigger: Sprint 10 readiness tests exposed that date-only plan formatting in UTC could make a same-day planned workout look like the wrong day for users outside UTC.

Lesson: Scheduled workout `yyyy-MM-dd` values are user-calendar values, not instants to normalize through UTC during matching or query construction.

Future rule: For plan/workout date-only strings, format and compare with the user's local calendar/timezone, and keep tests on the same calendar semantics as the app path.

### 2026-05-20 - Low Stress Is Not Low Recovery
Trigger: Sprint 10 readiness tests showed that the word "Low" in Garmin stress text was being treated as low recovery.

Lesson: Recovery classifiers must interpret metric direction by field, not by scanning all labels for alarming words.

Future rule: Treat low stress as healthy/neutral; only high or elevated stress should contribute to low-recovery decisions.

### 2026-05-12 - Thin OS Install
Trigger: User explicitly asked for a lightweight Agent OS, not a third-party framework or huge prompt file.

Lesson: Agent behavior changes best when workflow, memory, templates, and QA files exist in the repo, while router files stay short.

Future rule: Put detailed guidance under `.agent-os/`; keep root agent files token-efficient.

### 2026-05-12 - Nested Workspace Root
Trigger: Verification initially checked the nested iOS folder while the Agent OS was installed at the outer workspace root.

Lesson: This workspace has an outer folder and an inner GitHub-connected iOS repo, so path assumptions can be wrong.

Future rule: Before writing or verifying repo-level files, confirm whether paths are relative to the outer workspace or the GitHub repo root.

### 2026-05-12 - Conversation Spec Handoff
Trigger: Implementation request referenced an approved iOS feature spec, but the repo only had `docs/specs/README.md`.

Lesson: Conversation-level approval is easy for future agents to miss unless it becomes a repo artifact.

Future rule: For the first implementation step after planning, create or update a tracked spec/story artifact before runtime UI changes.

### 2026-05-12 - Explicit Integration Terms
Trigger: A coverage check failed because the IA mapping mentioned Apple Health but not the platform term HealthKit.

Lesson: Release and integration docs need both user-facing names and platform/API names so QA and future agents can find the right constraints.

Future rule: Include explicit platform terms in planning artifacts for integrations, permissions, capabilities, and TestFlight risk checks.

### 2026-05-12 - Unrelated Test Failure Scope
Trigger: Running the existing test target failed because test doubles use `jobDescription` while `ResumeOptimizationServiceProtocol` now requires `jobDescriptionId`.

Lesson: Validation can surface real but unrelated failures in a dirty worktree.

Future rule: Record exact failing files and symbols, but keep the current story scoped unless the failure blocks the story's own acceptance criteria.

### 2026-05-12 - Scan-First Test Fixtures
Trigger: The test target compiled after protocol label fixes but still failed because optimize tests lacked `jobDescriptionId`.

Lesson: The current optimization flow is scan-first and requires a persisted job description id before optimization.

Future rule: Update both XCTest and Swift Testing fixtures when required flow state changes, especially when a free-text field is replaced by an ID-backed backend record.

### 2026-05-13 - RunSmart Shell Must Not Expose ResumeBuilder Flows
Trigger: User corrected the direction after the shell preserved ResumeBuilder-era score, tailor, design, resume, and application flows.

Lesson: During the RunSmart migration, preserving old functionality in code is not the same as keeping it visible in the RunSmart app experience.

Future rule: Keep RunSmart screens focused on running jobs; hide or remove resume/job/ATS/design/application entry points unless an approved story explicitly includes them.

### 2026-05-14 - Route Matching Fixtures Need Realistic Offsets
Trigger: The first possible-match test used a route offset large enough that the service correctly returned no-match.

Lesson: Matching confidence tests should encode product meaning, not just desired labels; "possible" should be nearby/noisy, while far parallel routes are unrelated.

Future rule: Build route matching fixtures with realistic GPS drift and distance deltas for possible matches, and reserve larger spatial offsets for no-match cases.

### 2026-05-14 - Calendar Boundary Fixtures Need Calendar-Built Dates
Trigger: The first Story 6 month-boundary test used hard-coded epoch values that did not express the intended local calendar months.

Lesson: Epoch literals make calendar-boundary tests hard to audit and easy to get wrong.

Future rule: Use the same `Calendar`, `TimeZone`, and `DateComponents` in tests that assert local month, week, or day behavior.

### 2026-05-15 - Simulator XCTest Launch Stalls Are Not Test Passes
Trigger: Full iPhone 17 XCTest validation stalled after build/signing and ended with `NSMachErrorDomain Code=-308` when interrupted.

Lesson: A successful app build and a completed XCTest run are separate validation signals; a simulator launch failure should be reported as blocked, not folded into a pass.

Future rule: If a simulator XCTest run stalls during launch, stop it, record the exact launch error, and keep the completed build as separate validation instead of claiming a test pass.

### 2026-05-15 - App Repo Task Memory Is Canonical
Trigger: The workspace contained outer wrapper task files plus app-repo task files and loose duplicate `todo` copies, causing agents to read stale state.

Lesson: In a nested workspace, duplicated Agent OS memory becomes misleading faster than code changes.

Future rule: Treat `IOS RunSmart app/tasks/todo.md`, `tasks/lessons.md`, and `tasks/session-log.md` as canonical; keep outer task files as pointers only and remove loose duplicate task copies when found.

### 2026-05-15 - Physical Device QA Needs Unlock And Battery Baseline
Trigger: Device build and install succeeded, but `devicectl` launch failed because the connected iPhone was locked and no starting battery percentage had been recorded.

Lesson: Physical-device readiness has separate evidence layers: build, install, launch, hands-on outdoor recording, background continuation, and battery delta.

Future rule: Before starting physical-device manual QA, confirm the phone is unlocked and record starting battery percentage; do not treat build/install success as outdoor/background/battery validation.

### 2026-05-16 - Await Before Nil-Coalescing
Trigger: The first focused training-context test build failed because `trainingContext ?? await services.trainingContext(...)` placed an async call inside the synchronous autoclosure used by `??`.

Lesson: Swift async fallback work needs an explicit branch before awaiting.

Future rule: Do not put awaited fallback calls inside nil-coalescing expressions; branch explicitly before `await` because `??` uses a synchronous autoclosure.

### 2026-05-16 - Redact Device QA Evidence In Task Memory
Trigger: PR review flagged git-tracked task docs containing a personal device name, UDID, CoreDevice identifier, signing email/team ID, and local absolute path.

Lesson: QA evidence can be useful without storing raw personal or device identifiers in repo history.

Future rule: Redact personal device names, UDIDs, CoreDevice identifiers, emails, team IDs, and local absolute paths before committing task memory or QA evidence; keep full values only in private/local notes.

### 2026-05-17 - XCTest JSON Key Materialization
Trigger: The first focused Coach persistence test build failed because optional dictionary keys were passed into `Set` in a shape Swift could not type-check, then `String.init` mapping introduced overload ambiguity.

Lesson: JSON payload tests should materialize `[String]` keys plainly before comparing sets.

Future rule: When asserting JSON key sets from `Dictionary<String, Any>`, materialize optional keys explicitly before building a `Set`; avoid overload-prone `String.init` mapping.

### 2026-05-17 - Sequential Xcode Validation
Trigger: A build-for-testing/build validation attempt failed with an Xcode build database lock because two xcodebuild processes were running against the same DerivedData.

Lesson: Concurrent Xcode validation can create infrastructure failures unrelated to the code under test.

Future rule: Do not run multiple Xcode builds against the same DerivedData concurrently; build database locks are false failures, so run validation sequentially unless separate DerivedData paths are configured.

### 2026-05-17 - Focused XCTest Simulator Install Failure
Trigger: Focused Sprint 2 XCTest built the app and test bundle, then failed during simulator install/launch with `com.apple.CoreSimulator.SimError Code=405` and `NSMachErrorDomain Code=-308`.

Lesson: A focused XCTest can validate compile/link but still fail before test execution because the simulator install worker is unhealthy.

Future rule: If focused XCTest builds but fails at simulator install/launch with CoreSimulator error 405 and NSMach -308, treat it as simulator infrastructure failure and rely on build-for-testing plus app build until the simulator is reset.

### 2026-05-17 - Shared Service Protocol Additions Need Fallbacks
Trigger: Sprint 4 build-for-testing initially failed because a training-context test double did not implement newly added first-sync review APIs on `DeviceSyncing`.

Lesson: Optional service behavior can break unrelated tests when it is added to a shared protocol without defaults.

Future rule: When adding optional behavior to a shared service protocol, provide default extension fallbacks or update every test double in the same pass before validation.

### 2026-05-18 - RunSmart Backend Calls Must Avoid Legacy ResumeBuilder Base URLs
Trigger: Live Coach needed a new backend endpoint while `BackendConfig.apiBaseURL` still pointed to legacy ResumeBuilder infrastructure.

Lesson: RunSmart-native Supabase operations should use the Supabase project URL/function base directly unless a confirmed RunSmart web API route exists.

Future rule: For RunSmart Supabase Edge Functions, call `SupabaseManager.functionsBaseURL` with the Supabase publishable key and user JWT; do not route app-native Coach features through `BackendConfig.apiBaseURL`.

### 2026-05-18 - Local Env Imports Need Ignore Rules First
Trigger: User asked to copy RunSmart web API keys into the iOS workspace for backend use.

Lesson: Local env files can accidentally appear as untracked files if ignore rules are missing in the wrapper or nested app repo.

Future rule: Before copying local API secrets into the iOS workspace, add env file patterns to both wrapper and app `.gitignore`; never print secret values in logs or task memory.

### 2026-05-18 - Supabase RLS Policies Combine Permissively
Trigger: Live Coach migration added owner-scoped conversation/message policies, but the remote database still had older broad authenticated policies on the same tables.

Lesson: Adding safer RLS policies is not enough if existing permissive policies still allow access; Supabase/Postgres policies are ORed for the same command and role.

Future rule: After adding owner-scoped Supabase RLS policies, inspect and remove older broad authenticated policies on the same tables before calling the schema secure.

### 2026-05-19 - App Store Readiness Requires Archive Inspection
Trigger: App Store readiness inspection found the archive still exposed the project name as the app name, bundled a diagnostic markdown file, and used development signing even though builds succeeded.

Lesson: Passing local builds does not prove submission readiness; release evidence has to come from the archived app bundle and signing entitlements.

Future rule: Before App Store readiness claims, inspect the built archive bundle for display name, encryption declaration, bundled diagnostics, dSYMs, entitlements, and distribution-only signing; source checks alone are not enough.

### 2026-05-19 - Folder-Synchronized Xcode Projects Compile Untracked Sources
Trigger: App Store cleanup found untracked ResumeBuilder-era Swift files inside the folder-synced app root, and Xcode had been compiling them even though they were not tracked in git.

Lesson: In a folder-synchronized Xcode project, file presence under the synced root is enough to affect build and archive behavior.

Future rule: In this Xcode folder-synchronized project, untracked Swift files inside `IOS RunSmart app/` can still compile; before release, inspect and clean untracked source under the synced app root, not only tracked project references.

### 2026-05-18 - Verify PostgREST Reads With Real Auth Tokens
Trigger: Live Coach SQL/RLS checks passed, but deployed PostgREST reads from `conversation_messages` still returned no rows for a signed-in smoke-test user.

Lesson: SQL simulation and direct table reads can diverge in deployed Supabase flows, especially after schema/RLS evolution.

Future rule: For mobile history reload paths, verify with a real user JWT against the deployed REST/RPC surface. If direct table reads are unreliable, expose a narrow owner-filtered RPC and harden grants before wiring iOS to it.

### 2026-05-14 - Route Discovery Controls Need Real Wiring
Trigger: QA found Route Creator elevation/surface controls and generated-route buckets that did not affect loaded suggestions.

Lesson: Premium route UI loses trust quickly when controls look functional but are disconnected from route generation/ranking.

Future rule: For discovery/filter controls, verify each visible control changes service inputs, ranking, or explicit unavailable-state copy before marking the story complete.

### 2026-05-14 - MapKit Failure Should Not Hide Saved Routes
Trigger: First draft of MapKit failure state replaced the entire route list, hiding saved/past routes that were still available.

Lesson: Partial failures (generated routes unavailable) should degrade gracefully; unaffected buckets (Benchmarks, My Routes) must still render.

Future rule: Show failure/retry state only inside the affected section (Generated Nearby), not as a full-screen replacement. Saved and past routes must remain visible when only generated-route fetch fails.

### 2026-05-14 - Garmin Sync Idempotency Needs Explicit providerActivityID Guard
Trigger: Production syncNow processed only the newest Garmin run; Supabase syncNow processed all but had no cross-sync duplicate guard.

Lesson: generateRunReportIfMissing is idempotent for report generation, but processCompletedActivity still calls routeMatch and workout-completion on every run, so repeated calls for the same providerActivityID waste CPU and can produce redundant notifications.

Future rule: Before calling processCompletedActivity in any Garmin sync path, filter out runs whose providerActivityID already exists in the local store.

### 2026-05-15 - Connected-Service Lists Must Use Canonical Activity Rules
Trigger: Garmin recent activity UI could show raw short fragments even though import/consolidation logic treated activities more carefully.

Lesson: A raw provider row is not necessarily a user-visible workout; UI lists, report lists, and persistence need the same validity, hidden-run, dedupe, and fragment rules.

Future rule: Never render connected-service activity rows directly from provider tables. Normalize to canonical `RecordedRun` candidates first, then map back to display rows only for surviving provider IDs.

### 2026-05-26 - Mock Services Must Override generateWeeklySummary For Screenshots
Trigger: Phase 3 design review found WeeklyProgressCard invisible in App Store screenshots because MockRunSmartServices inherited the protocol-default `generateWeeklySummary()` returning `nil`. TodayTabView only renders the card when the value is non-nil.

Lesson: Protocol default implementations that return nil/empty are silent; any new conditional-render feature backed by a service call needs its mock override checked before screenshot capture or preview demos.

Future rule: After adding any `func foo() async -> T?` to a service protocol with a nil default, immediately add a non-nil mock override to MockRunSmartServices. Write a check in PRE-SCREENSHOT checklist: grep for `nil` returns in MockRunSmartServices against cards that render conditionally.

### 2026-05-20 - Return Xcode To Main After Merge
Trigger: After merging a PR, Xcode reopened on a temporary Codex branch while local `main` had diverged, leaving the branch picker noisy and builds showing stale errors.

Lesson: A successful PR validation branch is not the right local state for user handoff after merge; Xcode can also retain stale DerivedData from the previous branch.

Future rule: After merge handoff, align local `main` to `origin/main`, remove temporary local branches/worktrees, clear the app's DerivedData, and reopen Xcode on `main`.

### 2026-05-27 - Verify Throwing Decoder Fallbacks In Xcodebuild
Trigger: A Flex Week response compatibility decoder parsed with `swiftc -parse` but failed the Xcode build because a throwing nil-coalescing fallback was not explicitly handled.

Lesson: Parser-only validation is useful but not enough for Codable compatibility edits that use throwing expressions.

Future rule: After changing custom `Decodable` fallbacks, run an Xcode build before handoff and prefer explicit `if let` decode branches over throwing `??` expressions.

### 2026-06-01 - xcconfig-Based Secret Injection For API Keys
Trigger: PostHog API key was hardcoded in `RunSmartInfo.plist`, visible in git history.

Lesson: iOS API keys that must not appear in git should be injected through a committed wrapper xcconfig that optionally includes a gitignored secrets file. Pointing Xcode directly at the gitignored file breaks clean clones and CI before secrets are generated.

Setup for this project:
1. `RunSmartConfig.xcconfig` (committed) — defines safe defaults and `#include? "RunSmartSecrets.xcconfig"`
2. `RunSmartSecrets.xcconfig` (gitignored) — defines `POSTHOG_API_KEY = phc_...`
3. `RunSmartSecrets.xcconfig.example` (committed) — template with placeholder value
4. `RunSmartInfo.plist` uses `$(POSTHOG_API_KEY)` instead of the raw key
5. App target Debug and Release configs in `project.pbxproj` reference the committed wrapper config
6. On CI: `echo "POSTHOG_API_KEY = $POSTHOG_API_KEY" > RunSmartSecrets.xcconfig` before xcodebuild

Future rule: Never hardcode third-party API keys in plist files. Always use xcconfig injection so keys stay out of git.

### 2026-06-14 - Account Delete Must Not Delete From Views
Trigger: Live account-deletion smoke failed because the deployed `delete_account` Edge Function attempted to delete directly from the production `garmin_activity_points` view.

Lesson: Account deletion code must delete owned base tables or call safe RPCs; direct deletes against views can fail in production even when the table-like name looks deleteable in source.

Future rule: Before adding a relation to account-deletion cleanup, verify whether it is a base table or view in the live schema. If it is a view, delete the underlying owner-scoped base rows instead.

### 2026-06-14 - Native OAuth Must Complete The Server Exchange
Trigger: Garmin connect returned to the iOS app through `ASWebAuthenticationSession`, but the app only observed the callback and then polled Supabase; the gateway never received the returned `code` and `state` to persist tokens.

Lesson: Native OAuth callbacks are not complete until the app hands the authorization result back to the backend that owns the client secret/token exchange.

Future rule: For native OAuth flows routed through a web gateway, validate the full loop: request native redirect, receive custom-scheme callback, POST `code`/`state` to the gateway callback, persist connection/tokens, then poll or refresh UI.

### 2026-07-15 — Frozen activation snapshots must freeze exclusion evidence too

- For a reproducible decision snapshot, bound lifetime QA/device exclusion evidence at `snapshot_end`; later events must not rewrite an earlier cohort.
- Treat missing production-device flags as unknown, not false. A physical-install candidate must carry explicit false values for emulator, TestFlight, and sideload flags.

### 2026-07-18 — Debug CodeSign "detritus" failures are iCloud file-provider xattrs, not stale caches

- The repo lives under `~/Documents` (iCloud file-provider synced). Any derived-data path inside the repo gets `com.apple.FinderInfo`/`com.apple.fileprovider.fpfs#P` stamped on build outputs, and CodeSign rejects `RunSmartRunLiveActivityExtension.appex` with "resource fork, Finder information, or similar detritus not allowed" — this was the unexplained "resource-metadata signing noise" in the 2026-07-16 adaptive-preview QA report.
- Pre-build `xattr -cr` does not help; the file provider re-stamps outputs mid-build. The "Strip Disallowed Resource Metadata" script phase covers only non-Debug configs and only the main app bundle.
- Fix path: pass `-derivedDataPath` outside the synced volume (e.g. under `/private/tmp`) for every CLI `xcodebuild`. Also: don't pipe `xcodebuild` through `head` (SIGPIPE kills the build mid-run — redirect to a log file, grep afterwards), and prefer `-destination "platform=iOS Simulator,name=...,OS=..."` over id-parsing `-showdestinations`.
### 2026-07-21 — Upload readiness is not release authorization

Trigger: A telemetry-only repair was merged, archived, and uploaded the day after the prior App Store release, and the workflow advanced toward another submission before confirming the founder's desired weekly cadence.

Lesson: A technically release-ready build can remain a candidate. Uploading a build and needing production verification do not by themselves justify an immediate App Store submission.

Future rule: Before creating or submitting an App Store version, check the last public-release date and the founder's release cadence. If the cadence window is not open, hold the processed build and state that public-only verification remains gated; never convert telemetry urgency into an unapproved daily release.

### 2026-07-21 — The Apple sign-in chain is correctly configured; `sign_in_failed` throws away the only diagnostic that matters

Trigger: WP-52 inspected all five links of the Apple sign-in chain against live 1.1.1 (25) after 12 `ASAuthorizationError` code-1000 events across 4 devices and 0 first-time completions. Every link came back correct, so six weeks of app-side debugging had been aimed at a configuration hypothesis that the evidence does not support.

- **All five links are confirmed correct, and this is now settled — do not re-investigate them.** Both Apple-issued profiles for `com.runsmart.lite` carry `com.apple.developer.applesignin: [Default]`, including the App Store **distribution** profile issued 2026-07-19 (verified via `codesign -d --entitlements :-` on the archive plus `security cms -D -i` on the profile). Supabase is proven working by a matched pair on 2026-07-21: `user_signedup` / `provider: apple` / `grant_type: id_token` / **status 200** at 07:27:34Z, and a PostHog `sign_in_completed` from iOS 1.1.1 build 25 (`$is_testflight=false`) at 07:27:35.9Z. The Resumely June root cause (Services ID / .p8 never completed) is **not** this bug: those artifacts are only used by the web authorization-code flow and cannot raise an on-device `ASAuthorizationError`.
- **`Analytics.trackSignInFailed` records only `nsError.domain` and `nsError.code`, which makes every code-1000 unfalsifiable.** `ASAuthorizationError` 1000 is `.unknown` — a wrapper. The real cause is in `userInfo[NSUnderlyingErrorKey]` (an AuthKit/ AKAuthenticationError domain + code) and `localizedFailureReason`, and the app discards both. No further hypothesis about this bug can be tested until those are captured.
- **To make an already-authorized device behave like a first-time user, revoke the app, don't buy a device.** Settings → Apple ID → Sign-In & Security → Sign in with Apple → RunSmart → Stop Using Apple ID resets to the full first-time consent sheet. Deleting the Supabase user does **not** do this — it leaves the Apple-side authorization intact, which is why the 2026-07-20 and 2026-07-21 "clean install" tests both passed on the founder's iPhone14,5 and proved nothing about first-time consent. That trap has now produced two misleading green results.
- **Check whether the telemetry existed before treating a date range as a regression window.** `sign_in_failed` first shipped 2026-07-14 (`5fa2e00`), so pre-build-23 failure counts are unknown, not zero — an initial read of "failures start 2026-07-15" was an instrumentation artifact. The regression signal that *does* survive is the one measured by an event that existed throughout: non-founder `sign_in_completed` went 7-from-40-launchers in June to 0-from-~26 in July (p≈0.007), so the change is real and is not explained by traffic volume.

Future rule: When an on-device SDK error is a generic `.unknown`/code-1000 wrapper, capture the underlying error before forming any theory about it, and validate a "first-time user" repro by revoking the app's authorization rather than by clearing app or server state.

### 2026-07-21 — Supabase `auth.identities` settles "regression vs. always broken" when event telemetry cannot

Trigger: WP-52a step 3 challenged EXD-023's regression framing with a competing reading — if June's 7 successes were *also* already-authorized Apple IDs, nothing regressed and first-time sign-in may have been broken all along. July's data cannot distinguish the two, and the app emits no "was this a first authorization" property.

- **The provider identity table answers it directly.** `SELECT date_trunc('month', i.created_at), count(*) FROM auth.identities i JOIN auth.users u ON u.id = i.user_id WHERE i.provider = 'apple' GROUP BY 1` returned **7 Apple identities in June (2026-06-03 → 2026-06-18), all brand-new users**, and **1 in July** — the founder's own 07-21 test. An identity row is only created on a first authorization for that provider, so June's successes were genuine first-time authorizations. The regression framing holds: first-time Apple sign-in worked 7 times in June and has not worked once since **2026-06-18**.
- **Unlike Supabase auth *logs*, the auth *tables* are not subject to 24h retention.** WP-52 had to record "the 2026-07-15 failures are unrecoverable" because `get_logs` only reaches back a day. `auth.users` / `auth.identities` persist for the project's lifetime, so historical signup shape stays queryable long after the logs roll off. Reach for the tables, not the logs, for anything older than a day.
- **One caveat that will otherwise mislead:** deleting a Supabase user deletes its identity row, so a later re-signin creates a *new* identity even though Apple-side consent was never revoked. That is exactly what the founder's 07-21 row is. An identity row proves first-time-in-Supabase; it only proves first-time-in-Apple when the account was never deleted.

Future rule: Before accepting or rejecting a "regression" framing, look for a durable server-side table that records the event's first occurrence per user. Prefer it over analytics events, which may postdate the behavior, and over auth logs, which expire.

**Superseded 2026-07-22 on the conclusion, not the method.** The revoke-and-retry test showed first-time Apple sign-in *does* work on 1.1.1 (25), so the "has not worked since 2026-06-18" reading was wrong. The identity-table method is still right and still worth reusing; what it could not see is that **Apple's `sub` is stable across revoke and re-authorize**, so a new identity row proves "new to Supabase", never "new to Apple". See the entry below.

### 2026-07-22 — "Zero successes since date X" is not evidence that a path is broken for everyone

Trigger: WP-52 and WP-52a concluded that first-time Apple sign-in had been broken since 2026-06-18, from 7 stranger signups in June, 0 after, and 10 code-1000 failures across 4 device identifiers. A revoke-and-retry test on public 1.1.1 (25) then completed a genuine first-time sign-in on the first session, refuting it.

- **A zero-success window at low traffic cannot distinguish "broken for everyone" from "broken for some".** The July cohort was ~26 launchers with a handful of sign-in attempts; a per-user failure cause affecting a minority produces the same zero as a total outage. The p≈0.007 figure computed against June's rate assumed the failure was uniform, which is what was in question — the statistic could not test its own premise.
- **Check whether a failing device identifier is a real product.** `iPhone99,7` appeared among the four failing devices and is not an Apple model, so it is a simulator, spoofed, or automated client despite `$is_emulator=false`. One of every four "affected devices" was not a user. Validate model identifiers against real hardware before counting devices as evidence.
- **Sign in with Apple has device- and account-side preconditions the app cannot see:** the device must be signed into iCloud and the Apple ID must have two-factor authentication enabled. Both failures surface as a bare `ASAuthorizationError` 1000, indistinguishable from an app fault without the underlying error. Treat "code 1000 on some devices only" as an environment hypothesis first, not a code or configuration hypothesis.
- **The correct test was always the cheap one.** Revoking via Settings → Apple ID → Sign-In & Security → Sign in with Apple → app → Stop Using Apple ID takes ~20 minutes, needs no new build or device, and directly exercised the path six weeks of inference had been arguing about. It should have been run before any statistical argument was built, not after.

Future rule: When a funnel shows zero successes, state explicitly whether the data can distinguish universal from partial failure — and if it cannot, run the direct reproduction before publishing a rate-based conclusion. Never let a p-value stand in for an experiment that costs twenty minutes.

### 2026-08-04 — Instrumentation is inert until a build carrying it is public (SECOND OCCURRENCE)

Trigger: WP-60 story 4 shipped `auth_error_code` and `mode` to `main` on 2026-07-29 (`f58497a`), and the status line was updated to say the stories were "now *unblocked*: the next email failure will name its own cause." It was not true. `project.pbxproj` still read `MARKETING_VERSION 1.1.4` / `CURRENT_PROJECT_VERSION 29`, and 1.1.4 (29) went live 2026-07-26 — three days *before* the diagnostics existed. Five days of waiting for a self-describing failure could never have produced one.

- **This is the second time on the same feature.** EXD-023 recorded it on 2026-07-21 in almost those words. The first occurrence cost a week on the Apple path; this one cost five days on the email path.
- **The tell is always the same:** a merge to `main` gets described in the present tense ("the next failure will name itself") when what shipped is a commit, not a build. A merged diagnostic changes nothing observable until a build carrying it is in users' hands.
- **What actually broke the deadlock was not telemetry at all.** The cause was found in ~15 minutes by reproducing directly against production GoTrue with three curl probes plus a read of `auth.users`. The server-side truth was available the whole time and did not depend on any app build.

Future rule: never write "the next failure will tell us X" without first checking `CURRENT_PROJECT_VERSION` in `project.pbxproj` against the live App Store build. If the diagnostic is not in a public build, say "inert until a build ships" and state which build. And before waiting on telemetry for a server-mediated failure, ask whether the server can simply be asked — `auth.users`, `auth.identities`, the auth logs and a curl probe answer in minutes what a release cycle answers in a week.

### 2026-08-04 — A feature's evidence can predate the configuration it ships into

Trigger: the email/password fallback was justified in `SupabaseAuth.swift:91-93` with "password auth is already live on this project (12 confirmed email identities predate this change) and needs no server-side change to start working." Every one of those 12 accounts had `confirmation_sent_at = null` and was confirmed within ~40ms of creation — they were made while `mailer_autoconfirm` was **on**. By the time the fallback shipped the setting was **off**, so `signUp` returned a user with no session and the path could not sign anyone in during the session. The feature needed a server-side change from day one.

Lesson: "it already works on this project" read from historical rows is a claim about the configuration in force *when those rows were written*, not about the configuration in force now. Auth tables record outcomes, not the settings that produced them.

Future rule: before shipping anything that depends on a provider setting (`mailer_autoconfirm`, `disable_signup`, provider enablement, redirect URLs), read the setting live — `GET /auth/v1/settings` is public and takes one curl — and record the value in the PR. Never infer a current setting from the shape of old rows.

### 2026-08-04 — A funnel step that emits no event reads as a failure

Trigger: `EmailSignInModel.submit()` handled `signUp` returning `.confirmationRequired` by setting `phase` and emitting nothing — not `sign_in_completed`, not `sign_in_failed`. Person `9062f952` created a real account on 2026-07-28 (the `auth.users` row exists) and PostHog showed only a failure ten seconds later. WP-60 therefore read as "the fallback fails" when the truth was "the fallback creates accounts it cannot sign in", and the sequence had to be reconstructed from `auth.identities` timestamps.

Lesson: an outcome that is neither success nor failure still needs an event. Silence is not neutral in a funnel — it is indistinguishable from the step never happening, so the adjacent failure absorbs the whole story.

Future rule: when a flow has a third outcome (awaiting confirmation, queued, partially applied), give it its own event at the moment it happens. Enumerate the outcomes of every `switch` in a user-facing flow and check each arm emits something.

### 2026-08-04 — Archiving from a git worktree silently produces a telemetry-blind build

Trigger: the WP-67 Release build from the worktree came out with `POSTHOG_API_KEY` **empty (1 char)** and still reported BUILD SUCCEEDED. `RunSmartSecrets.xcconfig` is gitignored, so it exists only in the main checkout; a worktree gets the committed `RunSmartConfig.xcconfig` default, which is the empty string. Nothing in the build warns about this — `#include?` is the optional-include form and silently does nothing when the file is absent.

- The failure mode is the worst possible shape: the app installs, runs, signs in and looks completely normal, and emits **zero** events. It would read downstream as "no traffic" rather than "broken build", which is exactly the confusion WP-60 already lost a week to.
- This is the third variant of the same family in three weeks: instrumentation merged but not shipped (2026-07-21), instrumentation shipped but inert (2026-08-04), instrumentation present but keyless. All three look identical from PostHog: silence.

Future rule: **archive from the main checkout, never from a worktree** — or `cp RunSmartSecrets.xcconfig` into the worktree first. Before any archive, verify the built `Info.plist` carries a non-empty `POSTHOG_API_KEY`:

    /usr/libexec/PlistBuddy -c "Print :POSTHOG_API_KEY" "<built>.app/Info.plist"

Expect 47 chars starting `phc_`. Treat an empty value as a release blocker, not a warning.

### 2026-09-28 — A distribution-signed archive is not available with Xcode-managed profiles

Asked to prove the `.xcarchive` itself is Apple Distribution, the 1.1.8 archive was retried with `CODE_SIGN_STYLE = Manual`, `CODE_SIGN_IDENTITY = "Apple Distribution"` and the local "iOS Team Store Provisioning Profile" specifiers. Xcode refused: the profile "is Xcode managed, but signing settings require a manually managed profile". With automatic signing the archive is always Apple Development with `get-task-allow=true`; the distribution proof is the `-exportArchive` IPA. Do not retry the manual route unless a manually created App Store profile is installed. Export can also block silently in `codesign` on a keychain approval dialog for the distribution key (see 2026-06-04); check `ps` for a hung `codesign -f -s` before assuming a network stall.

### 2026-09-05 — Paused location updates need a new distance anchor

Stopping CLLocationManager during pause does not clear the last accepted fix. The first fix after resume counted displacement while paused (a synthetic 222m run became 1220m). Reset the distance anchor on resume; test movement during the pause and the persisted total. Raw route points still need explicit segmentation before route-derived splits/maps can claim pause-aware behavior.

### 2026-10-05: Implicit isolated deinit aborts synchronous tests on the iOS 26.3 runtime (SECOND OCCURRENCE)

Trigger: on `main` (1.1.8 (33)) ten synchronous tests died with SIGABRT on the iPhone 17 simulator (iOS 26.3): `malloc_report → swift_task_deinitOnExecutorImpl → swift_task_deinitOnExecutorMainActorBackDeploy → <Type>.__deallocating_deinit` for `SignInWallTracker`, `ActivationFirstFrameTracker`, `GuestJourneyStore` and the test spy `RegisterSpy`. PR #131 had already fixed the same crash in `EmailSignInModel` one type at a time, so every new class reopened it.

- `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` (Swift 6.3.2) gives every pure-Swift class with an implicit deinit an isolated one. A written `deinit` stays nonisolated; `NSObject` subclasses are unaffected.
- The abort needs three things together: the iOS 26.3 runtime, an isolated deinit, and the release happening inside a synchronous task-local binding on a thread with no Task. XCTest supplies the last one for every synchronous test (`XCTestCore.$currentErrorTracker`). A 15-line probe aborted on iOS 26.3 and survived on iOS 26.5; async tests survive on both.
- It went unnoticed because the release run (2026-09-28, 419/0) used an iOS 26.5 simulator.
- Not a shipped crash: app code and Supabase only bind task-locals with `async`, and below iOS 26 the back-deploy shim never calls the runtime function.

Future rule: every new `final class` (not `NSObject`, not `nonisolated`) whose teardown only releases stored properties gets `nonisolated deinit {}`. Run the suite on the iOS 26.3 iPhone 17 simulator as well as 26.5 before calling a release green.

## App Store privacy: verify new purposes after publishing

Adding Analytics to an existing linked data type can leave the new purpose unlinked in Apple’s saved product preview even when the initial wizard shows Yes. Reopen the wizard and explicitly correct the persisted linkage; reload and inspect See Details before claiming the privacy labels match the app.

## Release verification must gate upload

Use separate sequential tool calls (or explicit shell failure handling) so a failed artifact check cannot fall through to upload. Use `codesign -dvv` when checking Authority; `-dv` may omit certificate authority while the signature is valid.

## A present backend key is not a working backend key

Build 35 passed key-presence checks but live Auth rejected its packaged publishable key. Before upload, extract configuration from the actual archive/export and query live Auth settings; require success and expected providers. Keep ignored overrides aligned with committed defaults. Unit tests with injected gateways cannot prove production credentials work.
## 2026-10-18 — Never point an API client at a host that redirects
**Bug:** `RunSmartAPIBaseURL` was the bare `runsmart-ai.com`, which Vercel 308-redirects to `www`. URLSession follows a cross-host redirect but drops the `Authorization` header, so every signed-in call reached the server without its token. Plan generation returned 401 for every iOS user from 2026-09-27 (web #134 added the auth check) until 2026-10-18. Simulator tests stayed green because they never hit the real host.
**Rule:** the API base must be the host that serves the API with no redirect. Check it with `curl -s -o /dev/null -D - https://<base>/api/<route>`, and expect no `location:` header. `APIBaseURLTests` guards the value. A 401 "Sign in" from a signed-in client means "check for a redirect" before "check the token".

## 2026-10-29 — Default maps need an offline export path

Removing the share-map toggle made the old mapUnavailable advice impossible to follow. Image and video exports now share one map-failure fallback to stats-only artwork; cancellation still throws and invalid routes remain errors. Keep captions accurate even when no map renders. Regression tests inject map failure into the actual PNG/MP4 exporters.

## 2026-11-17 — Use fresh DerivedData after a handoff

An inherited Cursor build still held its Xcode database. Use fresh DerivedData after a handoff unless the inherited build process has been confirmed stopped.

## 2026-11-20 — Never save a placeholder as user data

Onboarding never asked for a name and saved "RunSmart Runner" instead. 24 of 25 production profiles had no real name, Today said "Good morning, RunSmart Runner", and every unnamed athlete looked identical in the coach list. Save an empty value and decide the fallback at display time, in one place (`Services/RunnerName.swift`). When a placeholder already shipped, treat it as empty on every read, client and server.

- **A migration file added after production already ran it trips the "new file must be newer than main" CI rule.** On 2026-11-26 the `athlete_display_name_placeholder` file (applied 2026-11-20 from a PR that never merged) had to land after Batch B. Renaming it to a newer timestamp would change replay order. Rule: keep the original timestamp, add it to `BACKFILLED_APPLIED` in `scripts/check_migrations.py`, and record it as applied in the ledger. Better: never apply a migration from an unmerged PR.

## 2026-12-06 — Screenshot tests: page tall screens, never squeeze them
A `UIWindow` render taller than about 2200 pt came out blank (P4.2 AX5 Coach Today, both 5200 and 3900 pt). Render 2000 pt pages with `.offset(y: -page)` and `.clipped()`, as `CoachTodayScreenshotTests` does. Give the content its natural height with `.fixedSize(horizontal: false, vertical: true)`: a fixed `.frame(height:)` shorter than the content squeezes the cards, so their text spills into the next card and looks like an app bug. Also: a compressible `Text` in an `HStack` beside fixed-size images loses its width first (day letters showed "I" for "M"), so give such labels `.fixedSize()`.
