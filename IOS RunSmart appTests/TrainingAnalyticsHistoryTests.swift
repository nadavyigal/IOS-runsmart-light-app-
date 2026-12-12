import XCTest
@testable import IOS_RunSmart_app

/// Codex review on #269: load and thresholds need 120 / 90 days of history, and
/// entered thresholds belong to one account.
@MainActor
final class TrainingAnalyticsHistoryTests: XCTestCase {
    private let keys = ["runsmart.runs", "runsmart.hiddenRuns"].map(RunSmartLocalStore.shared.storageKey)
    private var snapshot: [String: Any] = [:]
    private var suiteName = ""
    private var suite: UserDefaults!

    override func setUp() {
        super.setUp()
        for key in keys {
            snapshot[key] = UserDefaults.standard.object(forKey: key)
            UserDefaults.standard.removeObject(forKey: key)
        }
        suiteName = "TrainingAnalyticsHistoryTests.\(UUID().uuidString)"
        suite = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        for key in keys {
            if let value = snapshot[key] { UserDefaults.standard.set(value, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
        snapshot = [:]
        suite.removePersistentDomain(forName: suiteName)
        suite = nil
        super.tearDown()
    }

    private final class Account {
        var id: String?
        init(_ id: String?) { self.id = id }
    }

    /// A 60-minute run at threshold heart rate, `daysAgo` days before now.
    private func steadyRun(daysAgo: Int, now: Date) -> RecordedRun {
        let start = Calendar.current.date(byAdding: .day, value: -daysAgo, to: now)!.addingTimeInterval(-3 * 3600)
        return RecordedRun(
            id: UUID(),
            providerActivityID: nil,
            source: .runSmart,
            startedAt: start,
            endedAt: start.addingTimeInterval(3_600),
            distanceMeters: 10_000,
            movingTimeSeconds: 3_600,
            averagePaceSecondsPerKm: 360,
            averageHeartRateBPM: 160,
            routePoints: [],
            rpe: nil,
            syncedAt: nil
        )
    }

    func testAnalyticsWindowCoversLoadAndThresholdWindows() {
        XCTAssertGreaterThanOrEqual(ActivityConsolidationService.analyticsLookbackDays, TrainingLoadCalculator.historyDays)
        XCTAssertGreaterThanOrEqual(ActivityConsolidationService.analyticsLookbackDays, TrainingThresholds.estimateWindowDays)
    }

    /// The real path the screens use: ProductionRunSmartServices -> TrainingAnalyticsHistory
    /// -> load metrics. A steady runner (same 60-minute run every other day for 120 days)
    /// must read as "about usual", not as a spike.
    func testSteadyHistoryOlderThanFourteenDaysIsNotASpike() async {
        let now = Date()
        for daysAgo in stride(from: 0, to: 118, by: 2) {
            RunSmartLocalStore.shared.saveRun(steadyRun(daysAgo: daysAgo, now: now))
        }
        let thresholdStore = TrainingThresholdStore(defaults: suite, accountID: { "runner-a" })
        thresholdStore.enteredHeartRate = 160
        let services = ProductionRunSmartServices()

        let history = await TrainingAnalyticsHistory.load(from: services, thresholdStore: thresholdStore, now: now)
        let metrics = history.loadMetrics(now: now)

        let fourteenDaysAgo = Calendar.current.date(byAdding: .day, value: -14, to: now)!
        XCTAssertTrue(history.runs.contains { $0.startedAt < fourteenDaysAgo }, "analytics must see runs older than 14 days")
        XCTAssertGreaterThanOrEqual(history.runs.count, 55)
        XCTAssertEqual(metrics.status, .aboutUsual)
        XCTAssertEqual(metrics.acwr ?? 0, 1, accuracy: 0.3)

        // The 14-day screen list is what the screens used before: it shows a false spike.
        let recent = await services.recentRuns()
        let truncated = TrainingLoadCalculator.snapshot(runs: recent, thresholds: history.thresholds, now: now)
        XCTAssertGreaterThan(truncated.acwr ?? 0, 1.5)

        // The consistency tile sees all four recent weeks, not two.
        XCTAssertEqual(history.optimizationSummary(goal: "", now: now).consistency.value, "4 of 4 weeks")
    }

    func testThresholdsAreScopedToTheSignedInRunner() {
        let account = Account("RUNNER-A")
        let store = TrainingThresholdStore(defaults: suite, accountID: { account.id })

        store.enteredPaceSecondsPerKm = 300
        store.enteredHeartRate = 170

        // Runner A signs out, runner B signs in on the same device.
        account.id = "runner-b"
        XCTAssertNil(store.enteredPaceSecondsPerKm)
        XCTAssertNil(store.enteredHeartRate)
        XCTAssertNil(store.resolved(runs: []).thresholdHR)
        store.enteredHeartRate = 182

        // Signed out: nobody's entries.
        account.id = nil
        XCTAssertNil(store.enteredPaceSecondsPerKm)
        XCTAssertNil(store.enteredHeartRate)

        // Runner A signs back in and still has their own values (case-insensitive id).
        account.id = "runner-a"
        XCTAssertEqual(store.enteredPaceSecondsPerKm, 300)
        XCTAssertEqual(store.enteredHeartRate, 170)
        XCTAssertEqual(store.resolved(runs: []).hrSource, .entered)

        // clear() touches only the signed-in runner.
        store.clear()
        XCTAssertNil(store.enteredHeartRate)
        account.id = "runner-b"
        XCTAssertEqual(store.enteredHeartRate, 182)

        // Account deletion removes every entry on the device.
        store.clearAllAccounts()
        XCTAssertNil(store.enteredHeartRate)
        XCTAssertFalse(suite.dictionaryRepresentation().keys.contains { $0.hasPrefix(TrainingThresholdStore.keyPrefix) })
    }
}
