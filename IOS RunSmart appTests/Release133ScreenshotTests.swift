import SwiftUI
import XCTest
@testable import IOS_RunSmart_app

/// Release 1.3.3: draws every changed screen and writes PNGs. Skipped unless a folder is given:
///
///     TEST_RUNNER_R133_SHOTS=/tmp/r133 xcodebuild test ... -only-testing:"IOS RunSmart appTests/Release133ScreenshotTests"
@MainActor
final class Release133ScreenshotTests: XCTestCase {
    private let account = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000001")!

    private func folder() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["R133_SHOTS"], !path.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_R133_SHOTS to write screenshots.")
        }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A signed-in runner with a finished setup. With `offline`, the server never answers.
    private func session(offline: Bool = false) async throws -> SupabaseSession {
        let account = self.account
        let row = try JSONDecoder().decode(DBProfile.self, from: Data("""
        {"id":"\(account.uuidString)","auth_user_id":"\(account.uuidString)","email":"","name":"Maya",
         "goal":"First 5K","experience":"beginner","preferred_times":["Mon"],"days_per_week":3,"onboarding_complete":true}
        """.utf8))
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "Release133ScreenshotTests.\(UUID().uuidString)"))
        let store = RunSmartLocalStore(defaults: defaults, accountID: { account.uuidString })
        func make(_ offline: Bool) -> SupabaseSession {
            SupabaseSession(backend: SessionBackend(
                storedUserID: { account },
                restore: { if offline { throw URLError(.notConnectedToInternet) }; return account },
                fetchProfile: { _ in if offline { throw URLError(.notConnectedToInternet) }; return row },
                offlineChanged: { _ in }, reconnected: {},
                openDelay: .milliseconds(50), giveUpDelay: .milliseconds(100), retryDelay: { _ in .seconds(60) }
            ), store: store)
        }
        // The first, online launch saves the setup that the offline one opens with.
        for isOffline in offline ? [false, true] : [false] {
            let session = make(isOffline)
            session.connect()
            for _ in 0..<200 where session.screen != .main || session.isOffline != isOffline {
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertEqual(session.screen, .main)
            XCTAssertEqual(session.isOffline, isOffline)
            if isOffline == offline { return session }
            session.stopConnecting()
        }
        throw XCTSkip("unreachable")
    }

    private func shoot<Content: View>(
        _ view: Content, _ name: String, session: SupabaseSession, plan: PlanGenerationStore = PlanGenerationStore(),
        services: any RunSmartServiceProviding = DemoRunSmartServices(), height: CGFloat = 844,
        sizes: [(DynamicTypeSize, String)] = [(.large, ""), (.accessibility3, "-ax3")], wait: Double = 2, to folder: URL
    ) async throws {
        for (size, suffix) in sizes {
            let content = view
                .environment(\.dynamicTypeSize, size)
                .environment(\.locale, Locale(identifier: "en_GB"))
                .environment(\.runSmartServices, services)
                .environmentObject(AppRouter())
                .environmentObject(session)
                .environmentObject(plan)
                .environmentObject(CoachPresence())
                .environmentObject(AthleteFeedbackStore())
                .environmentObject(CoachLinkStore())
                .environmentObject(CoachV2Gate())
                .environmentObject(CoachModeStore())
                .environmentObject(AthleteBroadcastsModel())
                .environmentObject(RunRecorder())
                .preferredColorScheme(.light)
            let host = UIHostingController(rootView: content)
            host.overrideUserInterfaceStyle = .light
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: height))
            window.rootViewController = host
            window.makeKeyAndVisible()
            host.view.layoutIfNeeded()
            try await Task.sleep(for: .seconds(wait))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            let image = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
                host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
            }
            try XCTUnwrap(image.pngData()).write(to: folder.appendingPathComponent("\(name)\(suffix).png"))
            window.isHidden = true
        }
    }

    private func workout(_ distance: String, _ kind: WorkoutKind, _ title: String, detail: String = "", days: Int = 0,
                         minutes: Int? = nil, pace: Int? = nil) -> WorkoutSummary {
        let date = Calendar.current.date(byAdding: .day, value: days, to: Calendar.current.startOfDay(for: Date()))!
        return WorkoutSummary(id: UUID(), scheduledDate: date, planID: nil, weekday: "", date: "", kind: kind, title: title,
                              distance: distance, detail: detail, isToday: days == 0, isComplete: false,
                              durationMinutes: minutes, targetPaceSecondsPerKm: pace)
    }

    private var run: RecordedRun {
        let start = Date().addingTimeInterval(-3_600)
        return RecordedRun(id: UUID(), providerActivityID: nil, source: .runSmart, startedAt: start, endedAt: start.addingTimeInterval(540),
                           distanceMeters: 1_030, movingTimeSeconds: 540, averagePaceSecondsPerKm: 524, averageHeartRateBPM: nil,
                           routePoints: [], syncedAt: nil)
    }

    private func noPlanServices() -> RunSmartReadinessTests.TrainingContextTestServices {
        var services = RunSmartReadinessTests.TrainingContextTestServices()
        services.today = TodayRecommendation(readiness: 0, readinessLabel: "--", workoutTitle: "Rest Day", distance: "--", pace: "--:--",
                                             elevation: "--", coachMessage: "", rationale: "Rest is training too. Recovery today means a stronger effort tomorrow.")
        services.activePlan = nil
        return services
    }

    func testOffline() async throws {
        let folder = try folder()
        let offline = try await session(offline: true)
        defer { offline.stopConnecting() }
        try await shoot(ConnectionNeededView(onTryAgain: {}, onSignOut: {}).background(RunSmartBackground()), "f01-cant-reach", session: offline, wait: 0.5, to: folder)
        try await shoot(TodayTabView().background(RunSmartBackground()), "f01-today-offline", session: offline, to: folder)
    }

    func testTodayWithoutAPlan() async throws {
        let folder = try folder()
        let online = try await session()
        defer { online.stopConnecting() }
        let failed = PlanGenerationStore()
        NotificationCenter.default.post(name: .runSmartPlanGenerationStatusDidChange, object: RunSmartPlanGenerationStatus.failed)
        XCTAssertEqual(failed.state, .failed)
        try await shoot(TodayTabView().background(RunSmartBackground()), "f03-no-plan", session: online, plan: failed, services: noPlanServices(), to: folder)
        var known = noPlanServices()
        known.weekWorkouts = [workout("5 km", .easy, "Easy Run")]
        known.upcoming = known.weekWorkouts
        try await shoot(TodayTabView().background(RunSmartBackground()), "f03-f09-planned-no-pace", session: online, services: known, height: 1_900, to: folder)
    }

    func testMoments() async throws {
        let folder = try folder()
        let online = try await session()
        defer { online.stopConnecting() }
        for accent in [RunnerIdentityAccent.endurance, .speed, .comeback, .firstTimer] {
            let timeline = UserInsightService.projectGoalTimeline(goal: "First 5K", experience: "beginner")
            try await shoot(GoalTimelineMomentView(timeline: timeline, identityAccent: accent, onCTA: {}, onSkip: {}), "f07-timeline-\(accent)",
                            session: online, sizes: [(.large, "")], to: folder)
        }
        for (goal, level) in [("Marathon", "advanced"), ("10K PR", "advanced"), ("First 5K", "beginner")] {
            let identity = UserInsightService.getRunningIdentity(goal: goal, experience: level)
            try await shoot(RunnerIdentityMomentView(identity: identity, onCTA: {}, onSkip: {}), "f07-identity-\(identity.kind.rawValue)",
                            session: online, sizes: [(.large, "")], to: folder)
        }
        try await shoot(AchievementMomentView(context: .firstRun(distanceKm: 2.5), recordContext: "shot", onDismiss: {}), "f07-first-run", session: online, to: folder)
    }

    func testSuggestedRunAndWorkoutDetail() async throws {
        let folder = try folder()
        let online = try await session()
        defer { online.stopConnecting() }
        let next = workout("10 km", .long, "Long Run", days: 2, pace: 420)
        let report = SupabaseRunSmartServices.fallbackRunReport(for: run, recentRuns: [], upcomingWorkouts: [next])
        let outcome = PostActivityOutcome(canonicalRun: run, report: report, completedWorkout: nil, didCompletePlannedWorkout: false, debrief: nil)
        try await shoot(PostActivityPlanCard(outcome: outcome).padding().background(Color.surfaceBase), "f11-in-plan", session: online, height: 600, wait: 0.5, to: folder)
        try await shoot(NavigationStack { SecondaryFlowView(destination: .runReportDetail(report, run: run)) }, "f11-report", session: online, height: 2_400, to: folder)
        let coached = workout("3 km", .long, "Long Run 3 km", detail: "Long run · 3 km · 7:30–7:30 /km\n\nWalk breaks are fine. Keep it slow.", days: 1, pace: 450)
        try await shoot(NavigationStack { SecondaryFlowView(destination: .workoutDetail(coached)) }, "f28-detail", session: online, height: 1_400, to: folder)
        let unknown = workout("5 km", .easy, "Easy Run", days: 1)
        try await shoot(NavigationStack { SecondaryFlowView(destination: .workoutDetail(unknown)) }, "f28-unknown", session: online, height: 1_400, sizes: [(.large, "")], to: folder)
    }

    func testProfile() async throws {
        let folder = try folder()
        let online = try await session()
        defer { online.stopConnecting() }
        try await shoot(ProfileTabView(), "f14-profile", session: online, to: folder)
    }
}
