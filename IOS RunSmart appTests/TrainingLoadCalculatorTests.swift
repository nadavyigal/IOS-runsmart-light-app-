import XCTest
@testable import IOS_RunSmart_app

final class TrainingLoadCalculatorTests: XCTestCase {

    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    private let now = ISO8601DateFormatter().date(from: "2026-07-18T20:00:00Z")!
    private let hrThreshold = TrainingThresholds(thresholdSpeed: nil, thresholdHR: 160, speedSource: nil, hrSource: .entered)

    private func run(daysAgo: Int, minutes: Double, rpe: Int? = nil, hr: Int? = nil, route: [RunRoutePoint] = []) -> RecordedRun {
        let start = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: now))!.addingTimeInterval(7 * 3600)
        return RecordedRun(
            id: UUID(),
            providerActivityID: nil,
            source: .healthKit,
            startedAt: start,
            endedAt: start.addingTimeInterval(minutes * 60),
            distanceMeters: minutes * 160,
            movingTimeSeconds: minutes * 60,
            averagePaceSecondsPerKm: 375,
            averageHeartRateBPM: hr,
            routePoints: route,
            rpe: rpe,
            syncedAt: nil
        )
    }

    /// Straight line north at `speed` m/s, one fix every 5 s.
    private func route(minutes: Double, speed: Double) -> [RunRoutePoint] {
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        return stride(from: 0.0, through: minutes * 60, by: 5).map { t in
            RunRoutePoint(latitude: 32.08 + speed * t / 111_194.93, longitude: 34.78, timestamp: start.addingTimeInterval(t),
                          horizontalAccuracy: 5, altitude: nil)
        }
    }

    // MARK: - Run load methods (one scale: 100 = one hour at threshold)

    func testHeartRateLoadAtThresholdForAnHourIs100() {
        let load = TrainingLoadCalculator.loadResult(for: run(daysAgo: 0, minutes: 60, hr: 160), thresholds: hrThreshold)
        XCTAssertEqual(load.method, .heartRate)
        XCTAssertEqual(load.load ?? 0, 100, accuracy: 1e-9)
    }

    func testPaceBeatsHeartRateWhenARouteAndThresholdPaceExist() {
        let thresholds = TrainingThresholds(thresholdSpeed: 3.5, thresholdHR: 160, speedSource: .entered, hrSource: .entered)
        let easy = run(daysAgo: 0, minutes: 45, hr: 150, route: route(minutes: 45, speed: 2.8))
        let load = TrainingLoadCalculator.loadResult(for: easy, thresholds: thresholds)
        XCTAssertEqual(load.method, .pace)
        // 0.75 h x (2.8/3.5)^2 x 100 = 48 (shared-vector case "pace_easy_45min").
        XCTAssertEqual(load.load ?? 0, 48, accuracy: 0.05)
    }

    func testEffortRatingIsUsedOnlyWithoutPaceOrHeartRateThresholds() {
        let load = TrainingLoadCalculator.loadResult(for: run(daysAgo: 0, minutes: 60, rpe: 7, hr: 150), thresholds: .none)
        XCTAssertEqual(load.method, .rpe)
        XCTAssertEqual(load.load ?? 0, 100, accuracy: 1e-9)
    }

    func testRunWithoutAnyInputGetsNoLoadInsteadOfAnAssumedEffort() {
        let load = TrainingLoadCalculator.loadResult(for: run(daysAgo: 0, minutes: 30, hr: 150), thresholds: .none)
        XCTAssertEqual(load.method, .none)
        XCTAssertNil(load.load)
        XCTAssertNil(TrainingLoadCalculator.sessionLoad(for: run(daysAgo: 0, minutes: 30), thresholds: hrThreshold))
    }

    // MARK: - Trends

    func testSteadyTrainingSettlesAboutUsual() {
        // 40 min at threshold HR every other day for 120 days.
        let runs = stride(from: 0, to: 120, by: 2).map { run(daysAgo: $0, minutes: 40, hr: 160) }
        let snapshot = TrainingLoadCalculator.snapshot(runs: runs, thresholds: hrThreshold, now: now, calendar: calendar)
        XCTAssertEqual(snapshot.status, .aboutUsual)
        XCTAssertEqual(snapshot.acwr ?? 0, 1, accuracy: 0.3)
        XCTAssertGreaterThan(snapshot.chronicLoad, 0)
    }

    func testABigWeekAfterAQuietMonthIsMuchHigherThanUsual() {
        var runs = stride(from: 8, to: 60, by: 3).map { run(daysAgo: $0, minutes: 30, hr: 140) }
        runs += (0..<6).map { run(daysAgo: $0, minutes: 90, hr: 170) }
        let snapshot = TrainingLoadCalculator.snapshot(runs: runs, thresholds: hrThreshold, now: now, calendar: calendar)
        XCTAssertEqual(snapshot.status, .muchHigherThanUsual)
        XCTAssertGreaterThan(snapshot.acwr ?? 0, 1.5)
        XCTAssertLessThan(snapshot.freshness, 0, "recent load above base means negative freshness")
    }

    func testTrendsMatchTheSharedMathForTheSameDailyLoads() {
        let runs = [run(daysAgo: 2, minutes: 60, hr: 160), run(daysAgo: 1, minutes: 30, rpe: 7), run(daysAgo: 0, minutes: 60, hr: 160)]
        let thresholds = hrThreshold
        let series = TrainingLoadCalculator.series(runs: runs, thresholds: thresholds, days: 3, now: now, calendar: calendar)
        var daily = Array(repeating: 0.0, count: TrainingLoadCalculator.historyDays)
        daily[daily.count - 3] = 100
        daily[daily.count - 2] = 50
        daily[daily.count - 1] = 100
        let expected = TrainingAnalytics.loadTrends(daily).suffix(3)
        for (point, trend) in zip(series, expected) {
            XCTAssertEqual(point.acuteLoad, trend.recent, accuracy: 1e-9)
            XCTAssertEqual(point.chronicLoad, trend.base, accuracy: 1e-9)
        }
        XCTAssertEqual(series.map(\.dailyLoad), [100, 50, 100])
    }

    // MARK: - Scoring gate

    func testFewerThanFourRunsWithALoadIsInsufficientData() {
        let runs = [run(daysAgo: 1, minutes: 40, hr: 160), run(daysAgo: 3, minutes: 40, hr: 160), run(daysAgo: 5, minutes: 40, hr: 160),
                    run(daysAgo: 6, minutes: 40, hr: 150)]
        // Heart rate without any threshold gives no load, so none of these count yet.
        let snapshot = TrainingLoadCalculator.snapshot(runs: runs, thresholds: .none, now: now, calendar: calendar)
        XCTAssertEqual(snapshot.status, .insufficientData)
        XCTAssertNil(snapshot.acwr)
        XCTAssertEqual(TrainingLoadCalculator.runsInWindow(runs: runs, thresholds: .none, now: now, calendar: calendar), 0)
        XCTAssertEqual(TrainingLoadCalculator.runsInWindow(runs: runs, thresholds: hrThreshold, now: now, calendar: calendar), 4)
    }

    func testMinimumRunsConstantIsTheThresholdSnapshotActuallyUses() {
        let three = (0..<3).map { run(daysAgo: $0 * 2, minutes: 40, hr: 160) }
        let four = (0..<4).map { run(daysAgo: $0 * 2, minutes: 40, hr: 160) }
        XCTAssertEqual(TrainingLoadCalculator.minimumRunsForScoring, 4)
        XCTAssertEqual(TrainingLoadCalculator.snapshot(runs: three, thresholds: hrThreshold, now: now, calendar: calendar).status, .insufficientData)
        XCTAssertNotEqual(TrainingLoadCalculator.snapshot(runs: four, thresholds: hrThreshold, now: now, calendar: calendar).status, .insufficientData)
    }

    // MARK: - Series shape

    func testSeriesReturnsOnePointPerDayOldestFirst() {
        let series = TrainingLoadCalculator.series(runs: [], thresholds: hrThreshold, days: 28, now: now, calendar: calendar)
        XCTAssertEqual(series.count, 28)
        XCTAssertEqual(series.last?.date, calendar.startOfDay(for: now))
        XCTAssertEqual(series, series.sorted { $0.date < $1.date })
    }

    func testSeriesFinalPointMatchesTheCurrentSnapshot() throws {
        let runs = stride(from: 0, to: 40, by: 2).map { run(daysAgo: $0, minutes: 40, hr: 155) }
        let last = try XCTUnwrap(TrainingLoadCalculator.series(runs: runs, thresholds: hrThreshold, days: 28, now: now, calendar: calendar).last)
        let snapshot = TrainingLoadCalculator.snapshot(runs: runs, thresholds: hrThreshold, now: now, calendar: calendar)
        XCTAssertEqual(last.acuteLoad, snapshot.acuteLoad, accuracy: 1e-9)
        XCTAssertEqual(last.chronicLoad, snapshot.chronicLoad, accuracy: 1e-9)
        XCTAssertEqual(last.status, snapshot.status)
    }

    func testSeriesDoesNotCountRunsRecordedLaterToday() {
        let early = now.addingTimeInterval(-3600)
        var later = run(daysAgo: 0, minutes: 60, hr: 160)
        later.startedAt = now.addingTimeInterval(3600)
        var earlier = run(daysAgo: 0, minutes: 60, hr: 160)
        earlier.startedAt = early
        let series = TrainingLoadCalculator.series(runs: [earlier, later], thresholds: hrThreshold, days: 1, now: now, calendar: calendar)
        XCTAssertEqual(series.last?.dailyLoad ?? 0, 100, accuracy: 1e-9)
    }

    func testSeriesWithNonPositiveDaysIsEmpty() {
        XCTAssertTrue(TrainingLoadCalculator.series(runs: [], thresholds: hrThreshold, days: 0, now: now, calendar: calendar).isEmpty)
    }

    // MARK: - Status words (descriptive, not risk)

    func testStatusBandsAreHalfOpen() {
        XCTAssertEqual(TrainingLoadCalculator.status(for: 0.79), .lowerThanUsual)
        XCTAssertEqual(TrainingLoadCalculator.status(for: 0.8), .aboutUsual)
        XCTAssertEqual(TrainingLoadCalculator.status(for: 1.3), .higherThanUsual)
        XCTAssertEqual(TrainingLoadCalculator.status(for: 1.5), .muchHigherThanUsual)
    }

    func testRawValuesSentToTheCoachPromptAreUnchanged() {
        // coach_message flex_week reads load_status; keep the strings it already knows.
        XCTAssertEqual(TrainingLoadStatus.muchHigherThanUsual.rawValue, "highRisk")
        XCTAssertEqual(TrainingLoadStatus.aboutUsual.rawValue, "optimal")
    }

    // MARK: - Thresholds

    func testEnteredThresholdsWinOverEstimates() {
        let tempo = run(daysAgo: 3, minutes: 50, hr: 170)
        let thresholds = TrainingThresholds.resolve(enteredPaceSecondsPerKm: 300, enteredHR: 165, runs: [tempo], now: now, calendar: calendar)
        XCTAssertEqual(thresholds.thresholdSpeed ?? 0, 1_000 / 300, accuracy: 1e-9)
        XCTAssertEqual(thresholds.speedSource, .entered)
        XCTAssertEqual(thresholds.thresholdHR, 165)
        XCTAssertEqual(thresholds.hrSource, .entered)
    }

    func testThresholdsAreEstimatedFromOwnRunsOrLeftUnknown() {
        let tempo = run(daysAgo: 3, minutes: 50, hr: 170)
        let estimated = TrainingThresholds.resolve(enteredPaceSecondsPerKm: nil, enteredHR: nil, runs: [tempo], now: now, calendar: calendar)
        XCTAssertEqual(estimated.thresholdHR, 170)
        XCTAssertEqual(estimated.hrSource, .estimated)
        XCTAssertEqual(estimated.thresholdSpeed ?? 0, 160.0 / 60.0, accuracy: 1e-9)

        let short = run(daysAgo: 3, minutes: 25, hr: 175)
        let unknown = TrainingThresholds.resolve(enteredPaceSecondsPerKm: nil, enteredHR: nil, runs: [short], now: now, calendar: calendar)
        XCTAssertEqual(unknown, .none)
    }

    func testThresholdPaceTextRoundTrips() {
        XCTAssertEqual(ThresholdFormat.pace(292), "4:52")
        XCTAssertEqual(ThresholdFormat.parsePace("4:52"), 292)
        XCTAssertNil(ThresholdFormat.parsePace("1:59"))
        XCTAssertNil(ThresholdFormat.parsePace("4:75"))
        XCTAssertNil(ThresholdFormat.parsePace("abc"))
    }
}
