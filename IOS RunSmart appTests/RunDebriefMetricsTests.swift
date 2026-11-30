import XCTest
@testable import IOS_RunSmart_app

@MainActor
final class RunDebriefMetricsTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    private let now = ISO8601DateFormatter().date(from: "2026-07-18T20:00:00Z")!
    private let hrThreshold = TrainingThresholds(thresholdSpeed: nil, thresholdHR: 160, speedSource: nil, hrSource: .entered)

    private func run(daysAgo: Int, minutes: Double = 40, hr: Int? = 160, rpe: Int? = nil) -> RecordedRun {
        let start = calendar.date(byAdding: .day, value: -daysAgo, to: now)!.addingTimeInterval(-3600)
        return RecordedRun(id: UUID(), providerActivityID: nil, source: .healthKit, startedAt: start, endedAt: start.addingTimeInterval(minutes * 60),
                           distanceMeters: minutes * 160, movingTimeSeconds: minutes * 60, averagePaceSecondsPerKm: 375,
                           averageHeartRateBPM: hr, routePoints: [], rpe: rpe, syncedAt: nil)
    }

    func testNoInputsMeansNoMetricsAtAll() {
        let metrics = RunDebriefMetrics.make(run: run(daysAgo: 0, hr: nil), history: [], thresholds: .none, now: now, calendar: calendar)
        XCTAssertNil(metrics, "the coach then mentions no training metric")
    }

    func testOnlyMetricsThatExistAreFilledIn() throws {
        let metrics = try XCTUnwrap(RunDebriefMetrics.make(run: run(daysAgo: 0, minutes: 60), history: [], thresholds: hrThreshold, now: now, calendar: calendar))
        XCTAssertEqual(metrics.runLoad, 100)
        XCTAssertEqual(metrics.loadMethod, "heart_rate")
        XCTAssertEqual(metrics.effortRatio, 1)
        XCTAssertNil(metrics.base, "one run is not enough history for base")
        XCTAssertNil(metrics.loadTrend)
        XCTAssertNil(metrics.hillAdjustedPaceMinPerKm, "no route, no hill adjustment")
        XCTAssertNil(metrics.bestEffort)
    }

    func testTrendsAppearOnceThereIsHistory() throws {
        let history = stride(from: 1, to: 60, by: 2).map { run(daysAgo: $0) }
        let metrics = try XCTUnwrap(RunDebriefMetrics.make(run: run(daysAgo: 0), history: history, thresholds: hrThreshold, now: now, calendar: calendar))
        XCTAssertNotNil(metrics.base)
        XCTAssertNotNil(metrics.recentLoad)
        XCTAssertNotNil(metrics.loadTrend)
        XCTAssertFalse(metrics.loadTrend?.contains("risk") ?? true)
    }

    func testOnDevicePromptListsOnlyPresentMetricsAndHasTheRule() {
        var input = RunDebriefInput(distanceKm: 10, durationSeconds: 3_600, averagePaceMinPerKm: 6, averageHeartRateBPM: 160, workoutType: "Easy Run", recentRunsLast7Days: 3)
        XCTAssertFalse(OnDeviceDebriefPrompt.runSummary(for: input).contains("Run load"))

        input.metrics = RunDebriefMetrics(runLoad: 58, loadMethod: "heart_rate", effortRatio: 0.72)
        let summary = OnDeviceDebriefPrompt.runSummary(for: input)
        XCTAssertTrue(summary.contains("Run load: 58 points"))
        XCTAssertTrue(summary.contains("Effort: 72% of threshold effort"))
        XCTAssertFalse(summary.contains("base"))
        XCTAssertTrue(OnDeviceDebriefPrompt.instructions.contains("only if it is in the facts"))
    }

    func testCloudRequestOmitsMetricsUntilConsentIsDecided() throws {
        XCTAssertFalse(DebriefMetricsSharing.isCloudEnabled)
        let dto = RunSmartDTO.RunDebriefRequestDTO(runDistanceKm: 5, runDurationSeconds: 1_800, averagePaceMinPerKm: 6, averageHeartRateBPM: 150,
                                                   workoutType: "Easy Run", planPhase: nil, recentLoadDays: 2, limitations: [], metrics: nil)
        let json = try XCTUnwrap(String(data: JSONEncoder().encode(dto), encoding: .utf8))
        XCTAssertFalse(json.contains("metrics"))

        let withMetrics = RunSmartDTO.RunDebriefRequestDTO(runDistanceKm: 5, runDurationSeconds: 1_800, averagePaceMinPerKm: 6, averageHeartRateBPM: 150,
                                                           workoutType: "Easy Run", planPhase: nil, recentLoadDays: 2, limitations: [],
                                                           metrics: RunDebriefMetrics(runLoad: 40, loadMethod: "heart_rate"))
        let json2 = try XCTUnwrap(String(data: JSONEncoder().encode(withMetrics), encoding: .utf8))
        XCTAssertTrue(json2.contains("\"runLoad\":40"))
        XCTAssertFalse(json2.contains("effortRatio"), "nil fields are not sent")
    }
}
