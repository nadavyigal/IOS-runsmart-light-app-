import XCTest
@testable import IOS_RunSmart_app

final class TrainingLoadPresentationTests: XCTestCase {

    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    private let now = ISO8601DateFormatter().date(from: "2026-07-18T20:00:00Z")!
    private let thresholds = TrainingThresholds(thresholdSpeed: nil, thresholdHR: 160, speedSource: nil, hrSource: .entered)

    private func run(daysAgo: Int, minutes: Double, hr: Int? = 160, rpe: Int? = nil) -> RecordedRun {
        let start = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: now))!.addingTimeInterval(7 * 3600)
        return RecordedRun(
            id: UUID(), providerActivityID: nil, source: .healthKit,
            startedAt: start, endedAt: start.addingTimeInterval(minutes * 60),
            distanceMeters: minutes * 160, movingTimeSeconds: minutes * 60, averagePaceSecondsPerKm: 375,
            averageHeartRateBPM: hr, routePoints: [], rpe: rpe, syncedAt: nil
        )
    }

    private var steadyRuns: [RecordedRun] { stride(from: 0, to: 90, by: 2).map { run(daysAgo: $0, minutes: 40) } }

    private func presentation(_ runs: [RecordedRun]) -> TrainingLoadPresentation {
        TrainingLoadPresentation.make(from: TrainingLoadCalculator.series(runs: runs, thresholds: thresholds, days: 28, now: now, calendar: calendar))
    }

    func testUsualRangeIsDerivedFromBaseWithTheCalculatorsBands() throws {
        let point = try XCTUnwrap(presentation(steadyRuns).points.last)
        let series = TrainingLoadCalculator.series(runs: steadyRuns, thresholds: thresholds, days: 28, now: now, calendar: calendar)
        let base = try XCTUnwrap(series.last?.chronicLoad)
        XCTAssertEqual(point.usualLow, base * 0.8, accuracy: 1e-9)
        XCTAssertEqual(point.usualHigh, base * 1.3, accuracy: 1e-9)
        XCTAssertEqual(TrainingLoadPresentation.usualRatioRange, 0.8...1.3)
    }

    func testBandMembershipAgreesWithStatusForEveryPlottedDay() {
        let series = TrainingLoadCalculator.series(runs: steadyRuns, thresholds: thresholds, days: 28, now: now, calendar: calendar)
        let points = TrainingLoadPresentation.make(from: series).points
        let scored = series.filter { $0.status != .insufficientData }
        XCTAssertEqual(points.count, scored.count)
        for (point, day) in zip(points, scored) {
            XCTAssertEqual(point.isInsideUsualRange, day.status == .aboutUsual, "\(day.date)")
        }
    }

    func testCurrentValuesMirrorTheFinalSeriesPoint() throws {
        let series = TrainingLoadCalculator.series(runs: steadyRuns, thresholds: thresholds, days: 28, now: now, calendar: calendar)
        let p = TrainingLoadPresentation.make(from: series)
        let last = try XCTUnwrap(series.last)
        XCTAssertEqual(p.currentAcuteLoad, last.acuteLoad)
        XCTAssertEqual(p.currentChronicLoad, last.chronicLoad)
        XCTAssertEqual(p.currentACWR, last.acwr)
        XCTAssertEqual(p.status, last.status)
        XCTAssertEqual(p.windowDays, 28)
    }

    func testTooFewRunsWithALoadProducesNoChart() {
        let p = presentation([run(daysAgo: 1, minutes: 40), run(daysAgo: 3, minutes: 40)])
        XCTAssertFalse(p.hasChart)
        XCTAssertEqual(p.status, .insufficientData)
        XCTAssertEqual(p.daysCollected, 0)
    }

    func testEmptySeriesProducesEmptyPresentation() {
        XCTAssertEqual(TrainingLoadPresentation.make(from: []), .empty)
    }

    func testRunLoadListShowsTheLastWeekNewestFirstWithMethods() {
        let runs = [run(daysAgo: 1, minutes: 30, hr: nil, rpe: 7), run(daysAgo: 0, minutes: 60), run(daysAgo: 3, minutes: 20, hr: nil), run(daysAgo: 9, minutes: 60)]
        let entries = ExerciseLoadEntry.acuteWindow(runs: runs, thresholds: thresholds, days: 7, now: now, calendar: calendar)

        XCTAssertEqual(entries.count, 3, "the 9-day-old run is outside the week")
        XCTAssertEqual(entries.map(\.date), entries.map(\.date).sorted(by: >))
        XCTAssertEqual(entries.map(\.method), [.heartRate, .rpe, .none])
        XCTAssertEqual(entries[0].load ?? 0, 100, accuracy: 1e-9)
        XCTAssertEqual(entries[1].load ?? 0, 50, accuracy: 1e-9)
        XCTAssertNil(entries[2].load, "no input means no load, not an assumed effort")
    }

    func testRunLoadListWithNonPositiveDaysIsEmpty() {
        XCTAssertTrue(ExerciseLoadEntry.acuteWindow(runs: steadyRuns, thresholds: thresholds, days: 0, now: now, calendar: calendar).isEmpty)
    }
}
