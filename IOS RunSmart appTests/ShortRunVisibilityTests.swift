import XCTest
@testable import IOS_RunSmart_app

/// F06 (1.3.3): a saved, celebrated run under 1 km or 8 minutes was missing from Report and Profile.
/// Every run recorded or added in the app is now listed. Training decisions keep the old limits.
@MainActor
final class ShortRunVisibilityTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_000_000)

    private func run(
        _ source: RunSmartDataSource, km: Double, minutes: Double, hoursAgo: Double = 2, provider: String? = nil
    ) -> RecordedRun {
        let start = now.addingTimeInterval(-hoursAgo * 3_600)
        return RecordedRun(
            id: UUID(), providerActivityID: provider, source: source, startedAt: start, endedAt: start.addingTimeInterval(minutes * 60),
            distanceMeters: km * 1_000, movingTimeSeconds: minutes * 60, averagePaceSecondsPerKm: minutes * 60 / km,
            averageHeartRateBPM: nil, routePoints: [], syncedAt: nil
        )
    }

    private func visible(_ runs: [RecordedRun]) -> [RecordedRun] {
        ActivityConsolidationService.userVisibleRecentRuns(runs, now: now)
    }

    func testEveryRunSavedInTheAppIsListed() {
        let first = run(.runSmart, km: 1.03, minutes: 7.5)
        let tiny = run(.runSmart, km: 0.3, minutes: 2, hoursAgo: 30)
        XCTAssertEqual(visible([first, tiny]).map(\.id), [first.id, tiny.id])
    }

    func testShortImportsStayHidden() {
        XCTAssertTrue(visible([
            run(.garmin, km: 0.3, minutes: 3, provider: "g1"), run(.healthKit, km: 1.5, minutes: 7, hoursAgo: 30, provider: "h1"),
        ]).isEmpty)
    }

    func testAnAppRunMergedWithItsHealthCopyIsListedOnce() {
        let app = run(.runSmart, km: 0.8, minutes: 6)
        var copy = run(.healthKit, km: 0.8, minutes: 6, provider: "hk")
        copy.averageHeartRateBPM = 150
        let shown = visible([app, copy])
        XCTAssertEqual(shown.count, 1)
        XCTAssertEqual(shown.first?.source, .healthKit, "the richer copy wins the merge, and the run is still shown")
    }

    func testTheFourteenDayWindowStillApplies() {
        XCTAssertTrue(visible([run(.runSmart, km: 1.03, minutes: 7.5, hoursAgo: 15 * 24)]).isEmpty)
    }

    func testTrainingDecisionsKeepTheOldLimits() {
        let real = run(.runSmart, km: 5, minutes: 30, hoursAgo: 30)
        let tiny = run(.runSmart, km: 0.3, minutes: 2)
        XCTAssertEqual(visible([tiny, real]).trainingRuns.map(\.id), [real.id])
        XCTAssertEqual(ActivityConsolidationService.analyticsRuns([tiny, real], now: now).map(\.id), [real.id])
    }
}
