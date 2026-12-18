import XCTest
@testable import IOS_RunSmart_app

@MainActor
final class AppStoreReviewPromptTests: XCTestCase {
    private let suite = "AppStoreReviewPromptTests." + UUID().uuidString
    private let legacyKey = "runsmart.appStoreReview.promptedAfterFirstRun"
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 86_400
    private var requests = 0

    private func completeRun(at time: Date, active: Bool = true, previousRuns: Int = 0) {
        let defaults = UserDefaults(suiteName: suite)!
        AppStoreReviewPrompt.recordCompletion(defaults: defaults, previousRuns: previousRuns, now: time)
        AppStoreReviewPrompt.requestIfEligible(
            defaults: defaults, now: time,
            activeScene: { active ? "foreground" : nil },
            request: { scene in
                XCTAssertEqual(scene, "foreground")
                self.requests += 1
            }
        )
    }

    func testReprocessingSameRunDoesNotAdvanceMilestones() {
        let defaults = UserDefaults(suiteName: suite)!
        let saved = Analytics.shared
        defer {
            Analytics.shared = saved
            defaults.removePersistentDomain(forName: suite)
        }
        Analytics.shared = NullAnalyticsService()
        let run = RecordedRun(
            id: UUID(), providerActivityID: nil, source: .runSmart,
            startedAt: start, endedAt: start.addingTimeInterval(1800),
            distanceMeters: 5000, movingTimeSeconds: 1800, averagePaceSecondsPerKm: 360,
            averageHeartRateBPM: nil, routePoints: [], syncedAt: nil
        )
        Analytics.trackCompletedRunIfNeeded(run, defaults: defaults)
        Analytics.trackCompletedRunIfNeeded(run, defaults: defaults)
        XCTAssertEqual(defaults.integer(forKey: "runsmart.appStoreReview.completedRuns"), 1)
    }

    func testMissingSceneLeavesFirstAttemptPending() {
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        completeRun(at: start, active: false)
        XCTAssertEqual(requests, 0)
        XCTAssertNil(defaults.object(forKey: legacyKey))
        completeRun(at: start.addingTimeInterval(day))
        XCTAssertEqual(requests, 1)
        XCTAssertTrue(defaults.bool(forKey: legacyKey))
    }

    func testOnlyFirstThirdAndSixthRunWhenSpacedApart() {
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        for (index, expected) in [1, 1, 2, 2, 2, 3, 3, 3].enumerated() {
            completeRun(at: start.addingTimeInterval(Double(index) * 31 * day))
            XCTAssertEqual(requests, expected, "Run \(index + 1)")
        }
    }

    func testCooldownDefersMilestoneUntilNextCompletionAtThirtyDays() {
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        completeRun(at: start)
        completeRun(at: start.addingTimeInterval(day))
        completeRun(at: start.addingTimeInterval(30 * day - 1))
        XCTAssertEqual(requests, 1)
        completeRun(at: start.addingTimeInterval(30 * day))
        XCTAssertEqual(requests, 2)
        completeRun(at: start.addingTimeInterval(61 * day))
        XCTAssertEqual(requests, 2)
    }

    func testLegacyFlagStartsOneQuietPeriodAndPreservesPastRuns() {
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: legacyKey)
        completeRun(at: start, previousRuns: 5)
        completeRun(at: start.addingTimeInterval(29 * day))
        XCTAssertEqual(requests, 0)
        completeRun(at: start.addingTimeInterval(30 * day))
        completeRun(at: start.addingTimeInterval(61 * day))
        XCTAssertEqual(requests, 1)
    }

    func testMissedMilestonesDoNotQueueMultipleRequests() {
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        for _ in 1...6 { completeRun(at: start, active: false) }
        XCTAssertEqual(requests, 0)
        completeRun(at: start.addingTimeInterval(day))
        completeRun(at: start.addingTimeInterval(32 * day))
        XCTAssertEqual(requests, 1)
    }
}
