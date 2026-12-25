import XCTest
@testable import IOS_RunSmart_app

/// F05 (1.3.3): 1.03 km of a planned 2.5 km was celebrated as "Plan complete".
/// The runner now sees the coach's 80% rule: short of it is "Partly done", in plain numbers.
@MainActor
final class PlannedRunFitTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_798_000_000)

    private func workout(_ distance: String, minutes: Int? = nil, title: String = "Easy Run") -> WorkoutSummary {
        WorkoutSummary(
            id: UUID(), scheduledDate: start, planID: nil, weekday: "", date: "", kind: .easy, title: title,
            distance: distance, detail: "", isToday: true, isComplete: true, durationMinutes: minutes
        )
    }

    private func run(km: Double, minutes: Double) -> RecordedRun {
        RecordedRun(
            id: UUID(), providerActivityID: nil, source: .runSmart, startedAt: start, endedAt: start.addingTimeInterval(minutes * 60),
            distanceMeters: km * 1_000, movingTimeSeconds: minutes * 60,
            averagePaceSecondsPerKm: km > 0 ? minutes * 60 / km : 0, averageHeartRateBPM: nil, routePoints: [], syncedAt: nil
        )
    }

    private func outcome(_ run: RecordedRun, _ workout: WorkoutSummary?) -> PostActivityOutcome {
        PostActivityOutcome(canonicalRun: run, report: nil, completedWorkout: workout,
                            didCompletePlannedWorkout: workout != nil, debrief: nil)
    }

    func testARunShortOfThePlanIsPartlyDoneInPlainNumbers() throws {
        let result = outcome(run(km: 1.03, minutes: 9), workout("2.5 km", minutes: 20))
        XCTAssertEqual(PostActivityPlanCard.statusText(outcome: result, isShortActivity: false), "Partly done")
        let text = try XCTUnwrap(PostActivityPlanCard.planFitText(outcome: result, isShortActivity: false))
        XCTAssertEqual(text, "You ran 1.03 of 2.5 km planned. No need to make up the rest. Do your next run as planned.")
        XCTAssertTrue(result.didCompletePlannedWorkout, "the plan row stays used")
    }

    func testEightyPercentCountsAsDoneExactlyAsTheCoachSeesIt() throws {
        for (km, status) in [(2.0, "Plan complete"), (1.99, "Partly done"), (3.2, "Plan complete")] {
            let runner = outcome(run(km: km, minutes: km * 8), workout("2.5 km"))
            XCTAssertEqual(PostActivityPlanCard.statusText(outcome: runner, isShortActivity: false), status, "\(km) km")
            let coach = WorkoutAdherence.measure(plannedKm: 2.5, plannedMinutes: nil, ranKm: km, ranSeconds: Int(km * 480))
            XCTAssertEqual(coach == .done, status == "Plan complete")
        }
    }

    func testATimedPlanUsesMinutes() throws {
        let result = outcome(run(km: 2, minutes: 17), workout("40 min", minutes: 40))
        XCTAssertEqual(PostActivityPlanCard.statusText(outcome: result, isShortActivity: false), "Partly done")
        XCTAssertTrue(try XCTUnwrap(PostActivityPlanCard.planFitText(outcome: result, isShortActivity: false)).hasPrefix("You ran 17 of 40 min planned."))
        let done = outcome(run(km: 4, minutes: 33), workout("40 min", minutes: 40))
        XCTAssertEqual(PostActivityPlanCard.statusText(outcome: done, isShortActivity: false), "Plan complete")
    }

    func testAPlanWithNoTargetAndAnExtraRunKeepTheirWords() {
        XCTAssertEqual(PostActivityPlanCard.statusText(outcome: outcome(run(km: 1, minutes: 9), workout("--")), isShortActivity: false), "Plan complete")
        XCTAssertEqual(PostActivityPlanCard.statusText(outcome: outcome(run(km: 1, minutes: 9), nil), isShortActivity: false), "Extra run")
        XCTAssertEqual(PostActivityPlanCard.statusText(outcome: outcome(run(km: 0.2, minutes: 2), workout("2.5 km")), isShortActivity: true), "Review")
    }

    func testTheWrittenReportSaysTheSame() {
        let short = SupabaseRunSmartServices.fallbackRunReport(
            for: run(km: 1.03, minutes: 9), recentRuns: [], upcomingWorkouts: [workout("2.5 km", minutes: 20)]
        )
        XCTAssertTrue(short.notes.summary.hasSuffix("You ran 1.03 of 2.5 km planned."), short.notes.summary)
        XCTAssertEqual(short.notes.keyInsights?.contains("Plan impact: partly done."), true)
        let full = SupabaseRunSmartServices.fallbackRunReport(
            for: run(km: 2.5, minutes: 20), recentRuns: [], upcomingWorkouts: [workout("2.5 km", minutes: 20)]
        )
        XCTAssertTrue(full.notes.summary.hasSuffix("That covers today's planned Easy Run."), full.notes.summary)
        XCTAssertEqual(full.notes.keyInsights?.contains("Plan impact: planned run done."), true)
    }

    /// The report uses the plan card's own match rule, so it cannot credit a rest day or another run.
    func testTheWrittenReportCreditsOnlyTheRunThePlanAskedFor() {
        var strength = workout("45 min", minutes: 45, title: "Strength")
        strength.kind = .strength
        for other in [workout("Rest", title: "Rest Day"), strength, workout("3 km")] {
            let report = SupabaseRunSmartServices.fallbackRunReport(for: run(km: 12, minutes: 70), recentRuns: [], upcomingWorkouts: [other])
            XCTAssertTrue(report.notes.summary.contains("extra completed run"), "\(other.title): \(report.notes.summary)")
            XCTAssertEqual(report.notes.keyInsights?.contains("Plan impact: logged as extra training load."), true, other.title)
        }
        let restFirst = SupabaseRunSmartServices.fallbackRunReport(
            for: run(km: 2.5, minutes: 20), recentRuns: [], upcomingWorkouts: [workout("Rest", title: "Rest Day"), workout("2.5 km")]
        )
        XCTAssertTrue(restFirst.notes.summary.hasSuffix("That covers today's planned Easy Run."), restFirst.notes.summary)
    }
}
