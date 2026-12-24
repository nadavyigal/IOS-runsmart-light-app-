import Foundation
import Supabase

enum PreAuthScreen: String, CaseIterable, Sendable {
    case signInWall = "sign_in_wall"
    case emailSignIn = "email_sign_in"
    case terms
    case privacy
}

enum PermissionPromptOutcome: String, Sendable {
    case granted
    case denied
    case dismissed
    case failed
}

enum SignInWallEntry: String, Sendable {
    case coldLaunch = "cold_launch"
    case warmForeground = "warm_foreground"
    case backgroundReturn = "background_return"
}

extension Analytics {
    private static let completedRunFlagKey = "analytics.hasCompletedRun"
    private static let completedRunKeyPrefix = "analytics.completedRun."

    // MARK: - Activation Funnel

    static func trackAppLaunched() {
        shared.track("app_launched", properties: ["session_id": UUID().uuidString])
    }

    /// First resolved product surface after session loading. This is separate
    /// from `app_launched`: an app can launch and remain stuck on its transient
    /// loading surface without ever reaching a usable route.
    static func trackActivationFirstFrameRendered(screen: ActivationFirstFrameScreen) {
        shared.track("activation_first_frame_rendered", properties: [
            "screen": screen.rawValue
        ])
    }

    /// The server did not answer and the app opened from what this phone saved.
    static func trackLaunchOfflineOpened() {
        shared.track("launch_offline_opened", properties: [:])
    }

    static func trackPreAuthScreenViewed(_ screen: PreAuthScreen) {
        shared.track("pre_auth_screen_viewed", properties: ["screen": screen.rawValue])
    }

    static func trackPreAuthScreenDismissed(_ screen: PreAuthScreen) {
        shared.track("pre_auth_screen_dismissed", properties: ["screen": screen.rawValue])
    }

    // MARK: - Sign-in wall (activation cliff plan, S1)

    // Every event on this screen carries an explicit `screen` name: SwiftUI
    // `$screen` autocapture emits the same generic `UIHostingController<...>`
    // string for every screen, so it cannot distinguish the wall from anything
    // else. See `SignInWallTracker` for the viewed/tapped/abandoned semantics.

    static func trackSignInWallViewed() {
        shared.track("sign_in_wall_viewed", properties: [
            "screen": SignInWallTracker.screenName
        ])
    }

    static func trackSignInWallReached(entry: SignInWallEntry) {
        shared.track("sign_in_wall_reached", properties: [
            "screen": SignInWallTracker.screenName,
            "entry": entry.rawValue
        ])
    }

    static func trackSignInWallTapped() {
        // A wall tap is the explicit boundary for a new onboarding lifecycle.
        // Do not use resetUser() for this: authentication itself may reset the
        // anonymous PostHog identity before the same onboarding view remounts.
        didTrackOnboardingStart = false
        shared.track("sign_in_wall_tapped", properties: [
            "screen": SignInWallTracker.screenName
        ])
    }

    static func trackSignInWallAbandoned(dwellSeconds: Int) {
        shared.track("sign_in_wall_abandoned", properties: [
            "screen": SignInWallTracker.screenName,
            "dwell_seconds": dwellSeconds
        ])
    }

    // MARK: - Guest value before auth (RunSmart 1.1.6)

    static func trackGuestModeStarted(source: String = "sign_in_wall") {
        shared.track("guest_mode_started", properties: ["source": source])
    }

    static func trackGuestProfileCompleted(goal: String, experience: String, daysPerWeek: Int) {
        shared.track("guest_profile_completed", properties: [
            "goal": goal,
            "experience": experience,
            "days_per_week": daysPerWeek
        ])
    }

    static func trackGuestPlanPreviewViewed(
        goal: String,
        experience: String,
        daysPerWeek: Int,
        firstWorkoutType: String
    ) {
        shared.track("guest_plan_preview_viewed", properties: [
            "goal": goal,
            "experience": experience,
            "days_per_week": daysPerWeek,
            "first_workout_type": firstWorkoutType
        ])
    }

    static func trackGuestSignInPrompted(source: String) {
        shared.track("guest_sign_in_prompted", properties: ["source": source])
    }

    static func trackGuestAuthenticatedUpgrade() {
        shared.track("guest_authenticated_upgrade", properties: [:])
    }

    /// - Parameter mode: which branch of the email surface produced the session.
    ///   `nil` for the Apple path. Without it, sign-ins and sign-ups land in one
    ///   undifferentiated bucket and the funnel cannot be closed.
    static func trackSignInCompleted(method: String = "apple", mode: String? = nil) {
        var properties: [String: Any] = [
            "method": method,
            "screen": SignInWallTracker.screenName
        ]
        if let mode {
            properties["mode"] = mode
        }
        shared.track("sign_in_completed", properties: properties)
    }

    // `error_domain`/`error_code` are the whole point of this event: the open P0
    // is whether the seven observed `ASAuthorizationError` code-1000 failures are
    // a production outage or environment noise. Carrying them on every wall
    // failure makes that answer itself for future users without a device repro.
    //
    // WP-52a adds the unwrapped `NSUnderlyingErrorKey`. WP-52 cleared all five
    // Apple configuration links with artifacts, so code 1000 (`.unknown`) is a
    // wrapper around the only remaining lead. `has_underlying_error` is emitted
    // unconditionally and deliberately: a genuinely bare 1000 escalates to the
    // guest path, while a 1000 we merely failed to unwrap is an instrumentation
    // bug, and those two were indistinguishable in the data before this.
    /// Fires when a user picks a sign-in method other than the primary Apple
    /// button. Keeps the email path attributable as its own funnel instead of
    /// silently merging into the Apple numbers, so "did the fallback rescue
    /// anyone" stays a question the data can answer.
    static func trackSignInMethodSelected(method: String) {
        shared.track(
            "sign_in_method_selected",
            properties: [
                "screen": SignInWallTracker.screenName,
                "method": method
            ]
        )
    }

    /// The third outcome of a sign-in attempt, and the one that had no event.
    ///
    /// WP-67, reproduced against production Supabase 2026-08-04: the project runs
    /// `mailer_autoconfirm = false`, so `signUp` returns HTTP 200 with a user and
    /// no session. The account is genuinely created; the user simply is not
    /// signed in yet. That is neither `sign_in_completed` nor `sign_in_failed`,
    /// and before this it emitted nothing at all — so the step was invisible.
    ///
    /// It cost a real diagnosis. Person `9062f952` created an account at
    /// 2026-07-28 08:31:10Z and the only proof is the `auth.users` row; PostHog
    /// showed a bare failure ten seconds later and nothing before it, which is
    /// why WP-60 read as "the fallback fails" rather than "the fallback creates
    /// accounts it cannot sign in". Emit the step so the funnel can show where
    /// people actually stop.
    static func trackSignInPendingConfirmation(method: String, mode: String) {
        shared.track(
            "sign_in_pending_confirmation",
            properties: [
                "screen": SignInWallTracker.screenName,
                "method": method,
                "mode": mode
            ]
        )
    }

    /// - Parameter mode: which branch of the email surface produced this, when the
    ///   failure came from there. `nil` for the Apple path, which has no modes.
    static func trackSignInFailed(error: Error, method: String = "apple", mode: String? = nil) {
        let nsError = error as NSError
        var properties: [String: Any] = [
            "screen": SignInWallTracker.screenName,
            "method": method,
            "error_domain": nsError.domain,
            "error_code": nsError.code
        ]
        if let mode {
            properties["mode"] = mode
        }

        // WP-60. `error_code` above is `(error as NSError).code`, which for a Swift
        // enum is the case discriminant — NOT a meaningful server code. Swift lays
        // payload-carrying cases out first, so for `AuthError` the value 1 is
        // `.api`, the one case that wraps EVERY GoTrue response. Invalid
        // credentials, unconfirmed email, disabled provider and rate limiting all
        // arrive as code 1, which is why three failed email sign-ins on build 29
        // were indistinguishable and no cause could be named.
        //
        // `.api` also carries its payload in associated values rather than
        // `userInfo[NSUnderlyingErrorKey]`, so `has_underlying_error` is correctly
        // `false` here and can never carry the detail either. The real code is
        // reachable only through `AuthError.errorCode`, so read it explicitly.
        if let authError = error as? AuthError {
            properties["auth_error_code"] = authError.errorCode.rawValue
        }

        let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
        properties["has_underlying_error"] = underlying != nil

        if let underlying {
            properties["underlying_error_domain"] = underlying.domain
            properties["underlying_error_code"] = underlying.code
            properties["underlying_error_description"] =
                redactedForAnalytics(underlying.localizedDescription)
        }

        shared.track("sign_in_failed", properties: properties)
    }

    /// Strips user identifiers from an error description before it leaves the device.
    ///
    /// `trackSignInFailed` fires from the sign-in wall's catch-all, so it also sees
    /// Supabase and URL-loading errors whose descriptions can embed the runner's
    /// email or a bearer token. Redacting in the emitter rather than at the call
    /// site means a future `catch` cannot reintroduce the leak by forgetting.
    /// Exposed for tests.
    static func redactedForAnalytics(_ text: String) -> String {
        let patterns = [
            // Email, before the generic run rule — the local part alone would
            // otherwise survive as a short token.
            ("[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}", "[redacted-email]"),
            // JWT: three base64url segments. Matched ahead of the run rule so the
            // whole token collapses to one marker instead of three.
            ("eyJ[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+", "[redacted-token]"),
            // Any remaining opaque run — session ids, raw tokens, UUIDs without
            // hyphens. Real words in Apple's error copy do not reach 20 characters.
            ("[A-Za-z0-9_-]{20,}", "[redacted]")
        ]

        var redacted = text
        for (pattern, replacement) in patterns {
            redacted = redacted.replacingOccurrences(
                of: pattern,
                with: replacement,
                options: [.regularExpression]
            )
        }
        // Descriptions are diagnostic, not payloads; cap so a pathological error
        // cannot bloat every event on the wall.
        return String(redacted.prefix(300))
    }

    /// Guards `onboarding_started` against SwiftUI re-appearance.
    ///
    /// The emitter is `OnboardingView.onAppear` gated on `step == 0`, and `onAppear`
    /// runs on every appearance: re-mount, tab switch, and return from background.
    /// Observed 2026-07-20 in a single founder session — `onboarding_started` at
    /// 09:22:11 and again at 09:23:59 (immediately after `aha_moment_cta_clicked`)
    /// against one `onboarding_completed`, which halves the apparent completion rate.
    ///
    /// Cleared when a distinct sign-in-wall attempt begins so a genuinely new
    /// onboarding lifecycle on the same install is still counted.
    private static var didTrackOnboardingStart = false

    static func trackOnboardingStarted() {
        guard !didTrackOnboardingStart else { return }
        didTrackOnboardingStart = true
        shared.track("onboarding_started", properties: [:])
    }

    /// Test seam for the once-per-user guard above.
    static func resetOnboardingStartGuardForTesting() {
        didTrackOnboardingStart = false
    }

    static func trackOnboardingStepCompleted(stepNumber: Int, stepName: String) {
        shared.track("onboarding_step_completed", properties: [
            "step_number": stepNumber,
            "step_name": stepName
        ])
    }

    static func trackOnboardingCompleted(goal: String, experience: String, daysPerWeek: Int, completedAt: Date = Date()) {
        shared.track("onboarding_completed", properties: [
            "goal": goal,
            "experience": experience,
            "days_per_week": daysPerWeek,
            // WP-45: person property for D1/D7 cohort segmentation in PostHog.
            "$set": ["onboarding_completed_at": ISO8601DateFormatter().string(from: completedAt)]
        ])
    }

    // WP-45: the funnel had no signal for users who left mid-onboarding — only
    // completed steps were tracked, so an abandon at step 3 was invisible.
    static func trackOnboardingStepAbandoned(lastStep: String, dwellSeconds: Int) {
        shared.track("onboarding_step_abandoned", properties: [
            "last_step": lastStep,
            "dwell_seconds": dwellSeconds
        ])
    }

    // MARK: - Permission outcomes (WP-45)

    // Only the HealthKit *tap* was tracked before; location and notification
    // outcomes were invisible, so a user who denied GPS at first run looked
    // identical to one who never tried.
    static func trackPermissionRequested(kind: String) {
        shared.track("permission_requested", properties: ["kind": kind])
    }

    static func trackPermissionGranted(kind: String) {
        shared.track("permission_granted", properties: ["kind": kind])
    }

    static func trackPermissionDenied(kind: String) {
        shared.track("permission_denied", properties: ["kind": kind])
    }

    static func trackPermissionDismissed(kind: String) {
        shared.track("permission_dismissed", properties: ["kind": kind])
    }

    static func trackPermissionFailed(kind: String) {
        shared.track("permission_failed", properties: ["kind": kind])
    }

    static func trackPermissionOutcome(kind: String, outcome: PermissionPromptOutcome) {
        switch outcome {
        case .granted: trackPermissionGranted(kind: kind)
        case .denied: trackPermissionDenied(kind: kind)
        case .dismissed: trackPermissionDismissed(kind: kind)
        case .failed: trackPermissionFailed(kind: kind)
        }
    }

    static func trackHealthKitConnectFailed(reason: String) {
        shared.track("healthkit_connect_failed", properties: ["reason": reason])
    }

    static func trackPlanGenerated(planType: String, durationWeeks: Int) {
        shared.track("plan_generated", properties: [
            "plan_type": planType,
            "duration_weeks": durationWeeks
        ])
    }

    // MARK: - Plan generation lifecycle (WP-45)

    static func trackPlanGenerationStarted() {
        shared.track("plan_generation_started", properties: [:])
    }

    static func trackPlanGenerationSucceeded(durationMs: Int?) {
        shared.track("plan_generation_succeeded", properties: durationProperties(durationMs))
    }

    static func trackPlanGenerationFailed(durationMs: Int?, reason: PlanGenerationFailureReason) {
        var properties = durationProperties(durationMs)
        properties["reason"] = reason.rawValue
        shared.track("plan_generation_failed", properties: properties)
    }

    static func trackPlanGenerationTimedOut(durationMs: Int?) {
        shared.track("plan_generation_timed_out", properties: durationProperties(durationMs))
    }

    private static func durationProperties(_ durationMs: Int?) -> [String: Any] {
        guard let durationMs else { return [:] }
        return ["duration_ms": durationMs]
    }

    // MARK: - Run Engagement

    static func trackRunStarted(source: String) {
        shared.track("run_started", properties: ["source": source])
    }

    static func trackRunCompleted(
        distanceKm: Double,
        durationSeconds: Int,
        paceMinKm: Double,
        runType: String,
        isFirstRun: Bool = false
    ) {
        shared.track("run_completed", properties: [
            "distance_km": distanceKm,
            "duration_s": durationSeconds,
            "pace_min_km": paceMinKm,
            "run_type": runType,
            "is_first_run": isFirstRun
        ])
        if isFirstRun {
            shared.track("first_run_completed", properties: [
                "distance_km": distanceKm,
                "duration_s": durationSeconds,
                "run_type": runType
            ])
        }
    }

    static func trackCompletedRunIfNeeded(
        _ run: RecordedRun,
        runType: String? = nil,
        defaults: UserDefaults = .standard
    ) {
        let key = completedRunKey(for: run)
        guard !defaults.bool(forKey: key) else { return }

        let isFirst = !defaults.bool(forKey: completedRunFlagKey)
        AppStoreReviewPrompt.recordCompletion(
            defaults: defaults,
            previousRuns: isFirst ? 0 : defaults.dictionaryRepresentation().keys.filter {
                $0.hasPrefix(completedRunKeyPrefix)
            }.count
        )
        defaults.set(true, forKey: key)
        defaults.set(true, forKey: completedRunFlagKey)
        trackRunCompleted(
            distanceKm: run.distanceMeters / 1000,
            durationSeconds: Int(run.movingTimeSeconds),
            paceMinKm: run.averagePaceSecondsPerKm / 60,
            runType: runType ?? run.source.rawValue,
            isFirstRun: isFirst
        )
        AppStoreReviewPrompt.scheduleAfterRun(defaults: defaults)
    }

    static func trackRunAbandoned(durationSeconds: Int, distanceKm: Double) {
        shared.track("run_abandoned", properties: [
            "duration_s": durationSeconds,
            "distance_km": distanceKm
        ])
    }

    static func trackPostRunCardViewed(hasBenchmark: Bool, hasPlanMatch: Bool) {
        shared.track("post_run_card_viewed", properties: [
            "has_benchmark": hasBenchmark,
            "has_plan_match": hasPlanMatch
        ])
    }

    // MARK: - Coach

    static func trackCoachThreadOpened(entryPoint: String) {
        shared.track("coach_thread_opened", properties: ["entry_point": entryPoint])
    }

    static func trackCoachMessageSent(entryPoint: String, messageLength: Int) {
        shared.track("coach_message_sent", properties: [
            "entry_point": entryPoint,
            "message_length": messageLength
        ])
    }

    // MARK: - Plan

    static func trackPlanViewed(weekNumber: Int?, hasActivePlan: Bool) {
        var props: [String: Any] = ["has_active_plan": hasActivePlan]
        if let week = weekNumber { props["week_number"] = week }
        shared.track("plan_viewed", properties: props)
    }

    static func trackPlanWorkoutTapped(workoutType: String, weekNumber: Int?) {
        var props: [String: Any] = ["workout_type": workoutType]
        if let week = weekNumber { props["week_number"] = week }
        shared.track("plan_workout_tapped", properties: props)
    }

    static func trackPlanRunCTATapped(
        source: String,
        workoutType: String,
        scheduledToday: Bool,
        hasPriorRuns: Bool
    ) {
        shared.track("plan_run_cta_tapped", properties: [
            "source": source,
            "workout_type": workoutType,
            "scheduled_today": scheduledToday,
            "has_prior_runs": hasPriorRuns
        ])
    }

    static func trackFirstRunCTAViewed(workoutType: String, scheduledToday: Bool) {
        shared.track("first_run_cta_viewed", properties: [
            "workout_type": workoutType,
            "scheduled_today": scheduledToday
        ])
    }

    static func trackFirstRunCTATapped(action: String, workoutType: String) {
        shared.track("first_run_cta_tapped", properties: [
            "action": action,
            "workout_type": workoutType
        ])
    }

    static func trackFirstRunReminderScheduled(source: String, workoutType: String) {
        shared.track("first_run_reminder_scheduled", properties: [
            "source": source,
            "workout_type": workoutType
        ])
    }

    // WP-45: complements first_run_cta_viewed — fires the first time the user
    // actually sees their first planned workout rendered on Today.
    static func trackFirstWorkoutViewed(workoutType: String, defaults: UserDefaults = .standard) {
        let key = "analytics.hasViewedFirstWorkout"
        guard !defaults.bool(forKey: key) else { return }
        defaults.set(true, forKey: key)
        shared.track("first_workout_viewed", properties: ["workout_type": workoutType])
    }

    // MARK: - Run report generation (WP-45)

    static func trackRunReportGenerateTapped(source: String) {
        shared.track("run_report_generate_tapped", properties: ["source": source])
    }

    static func trackRunReportGenerateSucceeded(source: String) {
        shared.track("run_report_generate_succeeded", properties: ["source": source])
    }

    static func trackRunReportGenerateFailed(source: String) {
        shared.track("run_report_generate_failed", properties: ["source": source])
    }

    // MARK: - Insight consumption (WP-45)

    // Measures whether the differentiator (coaching insight) is actually
    // consumed, not just rendered.
    static func trackInsightExpanded(surface: String) {
        shared.track("insight_expanded", properties: ["surface": surface])
    }

    // MARK: - Progress sharing (WP-45)

    static func trackShareProgressTapped(payloadKind: String) {
        shared.track("share_progress_tapped", properties: ["payload_kind": payloadKind])
    }

    // share_progress_completed is deliberately NOT defined: ShareLink exposes no
    // completion callback, so a tracker here would be dead code that reads as a
    // wired event (the exact defect plan_generation_timed_out had). Add it only
    // with the UIActivityViewController migration that can observe completion.

    // MARK: - Routes

    static func trackRouteSelected(routeKind: String) {
        shared.track("route_selected", properties: ["route_kind": routeKind])
    }

    static func trackBenchmarkViewed(hasHistory: Bool, comparisonType: String) {
        shared.track("benchmark_viewed", properties: [
            "has_history": hasHistory,
            "comparison_type": comparisonType
        ])
    }

    static func trackRouteSaved(pointCount: Int) {
        shared.track("route_saved", properties: ["point_count": pointCount])
    }

    /// A route was attached to a run. `source` names the surface that did it
    /// (route_creator | route_selector | today_card) so route adoption is a
    /// measurable funnel per entry point.
    static func trackRouteUsedForRun(routeKind: String, source: String) {
        shared.track("route_used_for_run", properties: [
            "route_kind": routeKind,
            "source": source
        ])
    }

    // MARK: - Feature Adoption

    /// Human screen name for a tab, used for analytics attribution.
    static func screenName(for tab: RunSmartTab) -> String {
        switch tab {
        case .today:   "today"
        case .plan:    "plan"
        case .run:     "run"
        case .report:  "report"
        case .coach:   "coach"
        case .profile: "profile"
        }
    }

    /// Registers the current screen as a super property.
    ///
    /// WP-63 story 2. Measured on PostHog 171597 for the 30 days to 2026-07-29:
    /// **620 of 679 `$screen` events (91%) carried one of two generic names** —
    /// `UIHostingController<ModifiedContent<AnyView, RootModifier>>` alone
    /// covered 376 events across 49 people. Every real screen shared one bucket,
    /// which is why the 19 rage-clicks from 6 genuine users cannot be attributed
    /// to anywhere, and why turning on session replay before this would produce
    /// recordings nobody can filter.
    ///
    /// It has to be a registered super property rather than a `track` property:
    /// autocaptured events (`$screen`, `$rageclick`, `Application Opened`) never
    /// pass through ``Analytics/track(_:properties:)``. This is the same
    /// mechanism ``registerBuildIdentity()`` already uses to attach `app_version`
    /// to autocaptured events.
    ///
    /// Uses `screen` rather than PostHog's reserved `$screen_name`, matching the
    /// convention `SignInWallTracker` already established.
    static func registerCurrentScreen(_ name: String) {
        shared.register(properties: ["screen": name])
    }

    static func trackTabViewed(tabName: String) {
        shared.track("tab_viewed", properties: ["tab_name": tabName])
    }

    static func trackGarminSyncCompleted(importedCount: Int, skippedCount: Int) {
        shared.track("garmin_sync_completed", properties: [
            "imported_count": importedCount,
            "skipped_count": skippedCount
        ])
    }

    static func trackGarminConnectTapped() {
        shared.track("garmin_connect_tapped", properties: [:])
    }

    static func trackHealthKitSyncCompleted(importedCount: Int) {
        shared.track("healthkit_sync_completed", properties: [
            "imported_count": importedCount
        ])
    }

    /// One per newly imported Health run. `source_app` is a coarse class, never the raw bundle id.
    static func trackHealthKitWorkoutImported(sourceApp: HealthKitSourceApp, trigger: HealthKitImportTrigger) {
        shared.track("healthkit_workout_imported", properties: [
            "source_app": sourceApp.rawValue,
            "trigger": trigger.rawValue
        ])
    }

    /// `initial` is the call HealthKit makes right after the observer starts (every launch),
    /// not a real background wake; keep it apart so wake counts stay honest.
    static func trackHealthKitBackgroundWake(initial: Bool) {
        shared.track("healthkit_bg_wake", properties: ["initial": initial])
    }

    static func trackHealthKitBackgroundFetchResult(imported: Int, refreshed: Int, deleted: Int, error: String?) {
        var properties: [String: Any] = [
            "imported_count": imported,
            "refreshed_count": refreshed,
            "deleted_count": deleted
        ]
        if let error { properties["error"] = error }
        shared.track("healthkit_bg_fetch_result", properties: properties)
    }

    static func trackHealthKitDisclosureViewed(state: String) {
        shared.track("healthkit_disclosure_viewed", properties: [
            "connection_state": state
        ])
    }

    static func trackHealthKitConnectTapped() {
        shared.track("healthkit_connect_tapped", properties: [:])
    }

    // MARK: - User Identity

    /// Carries `is_internal_tester` in the traits so the person property is
    /// written the moment a profile exists, rather than waiting for the next
    /// tracked event to deliver its `$set`.
    static func identifyUser(userId: String) {
        shared.identify(userId: userId, traits: [
            internalTesterKey: registeredInternalTester ? "true" : "false"
        ])
    }

    static func resetUser(bundle: Bundle = .main) {
        shared.reset()
        // `reset()` clears super properties, so anything registered has to be
        // restored here or it silently disappears after sign-out. Re-resolving
        // rather than replaying the old value is deliberate: sign-out ends the
        // identity, and the build-level signals that survive it will resolve
        // the same way again.
        registerBuildIdentity(bundle: bundle)
        registerInternalTester()
    }

    // MARK: - Aha Moments

    static func trackAhaMomentFired(momentId: String, context: String? = nil) {
        var props: [String: Any] = [
            "moment_id": momentId,
            "variant": "C"
        ]
        if let context, !context.isEmpty {
            props["context"] = context
        }
        shared.track("aha_moment_fired", properties: props)
    }

    static func trackAhaMomentCTAClicked(momentId: String) {
        shared.track("aha_moment_cta_clicked", properties: [
            "moment_id": momentId,
            "variant": "C"
        ])
    }

    static func trackAhaMomentDismissed(momentId: String) {
        shared.track("aha_moment_dismissed", properties: [
            "moment_id": momentId,
            "variant": "C"
        ])
    }

    private static func completedRunKey(for run: RecordedRun) -> String {
        if let consolidatedID = run.consolidatedActivityID, !consolidatedID.isEmpty {
            return "\(completedRunKeyPrefix)\(run.source.rawValue).consolidated.\(consolidatedID)"
        }
        if let providerID = run.providerActivityID, !providerID.isEmpty {
            return "\(completedRunKeyPrefix)\(run.source.rawValue).provider.\(providerID)"
        }
        return "\(completedRunKeyPrefix)\(run.source.rawValue).local.\(run.id.uuidString)"
    }
}

// MARK: - Post-run debrief

extension Analytics {
    /// One event per post-run debrief. Measures the opt-in on-device experiment
    /// against the cloud coach. Never carries the debrief text.
    static func trackRunDebriefGenerated(
        trigger: RunDebriefTrigger,
        result: PostRunDebriefModel.Source,
        totalLatencyMs: Int,
        attempts: [RunDebriefAttempt],
        onDeviceOptedIn: Bool,
        onDeviceUnavailable: OnDeviceDebrief.Unavailable?
    ) {
        let onDevice = attempts.first { $0.generator == "on_device" }
        let cloud = attempts.first { $0.generator == "cloud" }
        var props: [String: Any] = [
            "trigger": trigger.rawValue,
            "source": result.rawValue,
            "latency_ms": totalLatencyMs,
            "on_device_opted_in": onDeviceOptedIn,
            "on_device_ready": onDeviceUnavailable == nil,
            "on_device_unavailable_reason": onDeviceUnavailable?.rawValue ?? "none",
            "on_device_outcome": onDevice?.outcome.rawValue ?? "not_tried",
            "cloud_outcome": cloud?.outcome.rawValue ?? "not_tried",
        ]
        if let onDevice {
            props["on_device_latency_ms"] = onDevice.latencyMs
            if let errorType = onDevice.errorType {
                props["on_device_error_type"] = errorType
            }
        }
        shared.track("run_debrief_generated", properties: props)
    }
}
