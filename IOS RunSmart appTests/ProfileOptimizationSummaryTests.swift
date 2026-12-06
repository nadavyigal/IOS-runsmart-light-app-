import XCTest
@testable import IOS_RunSmart_app

final class ProfileOptimizationSummaryTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    private let now = ISO8601DateFormatter().date(from: "2026-07-18T20:00:00Z")!

    private func run(daysAgo: Int, minutes: Double = 40, hr: Int? = 160, routeSpeed: Double? = nil) -> RecordedRun {
        let start = calendar.date(byAdding: .day, value: -daysAgo, to: now)!.addingTimeInterval(-3600)
        let route: [RunRoutePoint] = routeSpeed.map { speed in
            stride(from: 0.0, through: minutes * 60, by: 5).map { t in
                RunRoutePoint(latitude: 32.08 + speed * t / 111_194.93, longitude: 34.78, timestamp: start.addingTimeInterval(t), horizontalAccuracy: 5, altitude: nil)
            }
        } ?? []
        return RecordedRun(id: UUID(), providerActivityID: nil, source: .healthKit, startedAt: start, endedAt: start.addingTimeInterval(minutes * 60),
                           distanceMeters: minutes * 160, movingTimeSeconds: minutes * 60, averagePaceSecondsPerKm: 375,
                           averageHeartRateBPM: hr, routePoints: route, syncedAt: nil)
    }

    func testNoRunsShowsReasonsInsteadOfNumbers() {
        let summary = ProfileOptimizationSummary.make(goal: "10K", runs: [], thresholds: .none, now: now, calendar: calendar)
        XCTAssertEqual(summary.goal.value, "--")
        XCTAssertEqual(summary.goal.detail, "Needs a 5 km run with GPS")
        XCTAssertEqual(summary.consistency.value, "--")
        XCTAssertEqual(summary.base.value, "--")
        XCTAssertNil(summary.consistency.sparkline)
        XCTAssertNil(summary.base.sparkline)
    }

    func testValuesComeFromTheRunnersRuns() {
        let thresholds = TrainingThresholds(thresholdSpeed: nil, thresholdHR: 160, speedSource: nil, hrSource: .entered)
        var runs = stride(from: 0, to: 60, by: 3).map { run(daysAgo: $0) }
        runs.append(run(daysAgo: 4, minutes: 30, routeSpeed: 3.2))
        let summary = ProfileOptimizationSummary.make(goal: "10K", runs: runs, thresholds: thresholds, now: now, calendar: calendar)

        XCTAssertEqual(summary.goal.title, "10K")
        XCTAssertEqual(summary.goal.value, "26:03", "5000 m at 3.2 m/s = 1563 s (shared-vector case flat_3_2)")
        XCTAssertEqual(summary.consistency.value, "4 of 4 weeks")
        XCTAssertNotEqual(summary.base.value, "--")
        XCTAssertNotNil(summary.base.sparkline)
    }

    func testDurationFormatting() {
        XCTAssertEqual(ProfileOptimizationSummary.formatDuration(1_563), "26:03")
        XCTAssertEqual(ProfileOptimizationSummary.formatDuration(3_725), "1:02:05")
    }
}
