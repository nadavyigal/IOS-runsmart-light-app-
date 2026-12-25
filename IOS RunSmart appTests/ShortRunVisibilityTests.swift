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

    // MARK: From the 1.3.3 reviews

    /// Two short runs a few minutes apart were merged into one, and the second was never uploaded.
    func testTwoAppRunsMinutesApartStayTwoRuns() {
        for (km, minutes) in [(0.5, 4.0), (1.1, 8.5)] {
            let first = run(.runSmart, km: km - 0.1, minutes: minutes - 1, hoursAgo: 2)
            var second = run(.runSmart, km: km, minutes: minutes, hoursAgo: 2)
            second.startedAt = first.endedAt.addingTimeInterval(120)
            second.endedAt = second.startedAt.addingTimeInterval(minutes * 60)
            XCTAssertEqual(visible([first, second]).map(\.id), [second.id, first.id])
            var synced = first
            synced.syncedAt = now
            XCTAssertEqual(ActivityConsolidationService.canonicalRun(for: second, in: [synced]).id, second.id, "this is the run that is uploaded")
        }
    }

    func testEachAppRunKeepsItsOwnHealthCopy() throws {
        let first = run(.runSmart, km: 1.0, minutes: 8)
        var second = run(.runSmart, km: 1.1, minutes: 8)
        second.startedAt = first.endedAt.addingTimeInterval(120)
        second.endedAt = second.startedAt.addingTimeInterval(480)
        let copies = [first, second].map { app in
            var copy = app
            copy.id = UUID()
            copy.source = .healthKit
            copy.providerActivityID = "hk-\(app.distanceMeters)"
            return copy
        }
        for order in [[first, second] + copies, copies.reversed() + [second, first]] {
            let groups = ActivityConsolidationService.groups(for: order)
            XCTAssertEqual(groups.count, 2)
            for group in groups {
                XCTAssertEqual(Set(group.runs.map(\.distanceMeters)).count, 1, "a copy joined the other run")
            }
        }
    }

    func testTheCoachDoesNotCountShortTestRunsAsTraining() async {
        var services = RunSmartReadinessTests.TrainingContextTestServices()
        let real = run(.runSmart, km: 5, minutes: 30, hoursAgo: 30)
        services.runs = (1...5).map { run(.runSmart, km: 0.2, minutes: 2, hoursAgo: Double($0)) } + [real]
        let context = await services.trainingContext(for: .today)
        XCTAssertEqual(context.activity.recentRunCount, 1)
        XCTAssertEqual(context.activity.recentRuns.count, 1)
    }

    /// The report ID rounds the start and the distance, so two short tests shared one report.
    func testTwoRunsThatRoundTheSameHaveTheirOwnReports() {
        // Starts on a 5-minute mark, so two minutes later still rounds to it.
        let first = run(.runSmart, km: 0.30, minutes: 1.5, hoursAgo: 2 + 100.0 / 3_600)
        var second = run(.runSmart, km: 0.32, minutes: 1.5)
        second.startedAt = first.startedAt.addingTimeInterval(120)
        second.endedAt = second.startedAt.addingTimeInterval(90)
        let alone = ActivityConsolidationService.consolidatedRuns([first]).map(SupabaseRunSmartServices.reportRunID)
        let ids = { (runs: [RecordedRun]) in
            Dictionary(uniqueKeysWithValues: ActivityConsolidationService.consolidatedRuns(runs).map { ($0.id, SupabaseRunSmartServices.reportRunID(for: $0)) })
        }
        let both = ids([first, second])
        XCTAssertEqual(Set(both.values).count, 2)
        XCTAssertEqual(both[first.id], alone.first, "the report already saved for the first run stays its own")
        XCTAssertEqual(both, ids([second, first]))
        XCTAssertEqual(both, ids(ActivityConsolidationService.consolidatedRuns([first, second])))
    }

    func testTheCoachDoesNotReadReportsOfShortTestRuns() async {
        var services = RunSmartReadinessTests.TrainingContextTestServices()
        let real = run(.runSmart, km: 5, minutes: 30, hoursAgo: 30)
        let tests = (1...4).map { run(.runSmart, km: 0.2, minutes: 2, hoursAgo: Double($0)) }
        services.runs = ActivityConsolidationService.consolidatedRuns(tests + [real])
        services.reports = services.runs.map {
            SupabaseRunSmartServices.fallbackRunReport(for: $0, recentRuns: [], upcomingWorkouts: []).summary
        }
        let context = await services.trainingContext(for: .today)
        XCTAssertEqual(context.reports.count, 1)
        XCTAssertEqual(context.reports.first?.distance, "5.00 km")
    }

    /// Profile's weekly distance and the plan baseline read this. A 200 m test is not training.
    func testTheWeeklyAverageLeavesOutShortTestRuns() {
        let tests = (1...5).map { run(.runSmart, km: 0.8, minutes: 5, hoursAgo: Double($0)) }
        let real = run(.runSmart, km: 8, minutes: 48, hoursAgo: 30)
        XCTAssertEqual(TrainingDataBaseline.averageWeeklyDistanceKm(from: tests + [real], now: now), 2)
        XCTAssertNil(TrainingDataBaseline.averageWeeklyDistanceKm(from: tests, now: now), "Profile asks for a baseline")
    }

    func testReportsOfOneDayAreNewestFirstAndTodayOpensTheTrainingRun() throws {
        let planned = run(.runSmart, km: 5, minutes: 30, hoursAgo: 4)
        let test = run(.runSmart, km: 0.3, minutes: 2, hoursAgo: 2)
        let pairs = [planned, test].map { ($0, SupabaseRunSmartServices.fallbackRunReport(for: $0, recentRuns: [], upcomingWorkouts: [])) }
        for order in [pairs, pairs.reversed()] {
            XCTAssertEqual(SupabaseRunSmartServices.newestFirst(order).map(\.0.id), [test.id, planned.id])
        }
        let summaries = SupabaseRunSmartServices.newestFirst(pairs).map(\.1.summary)
        let opened = SupabaseRunSmartServices.report(for: planned, in: summaries)
        XCTAssertEqual(opened?.runID, SupabaseRunSmartServices.reportRunID(for: planned))
        XCTAssertEqual(SupabaseRunSmartServices.report(for: nil, in: summaries)?.id, summaries.first?.id)
    }
}
