import XCTest
@testable import IOS_RunSmart_app

/// F03 (1.3.3): with no plan, Today still showed "Rest Day", "6:10 /km" and "Week 1 of 8".
/// A pace or time the plan does not have is now left out, never filled in.
@MainActor
final class NoInventedNumbersTests: XCTestCase {
    private func workout(_ distance: String, kind: WorkoutKind = .easy, minutes: Int? = nil, pace: Int? = nil) -> WorkoutSummary {
        WorkoutSummary(id: UUID(), scheduledDate: Date(), planID: nil, weekday: "", date: "", kind: kind, title: "Run",
                       distance: distance, detail: "", isToday: true, isComplete: false,
                       durationMinutes: minutes, targetPaceSecondsPerKm: pace)
    }

    private func display(_ workout: WorkoutSummary, pace: String = "--:--") -> TodayWorkoutDisplayModel {
        TodayWorkoutDisplayModel.make(
            recommendation: TodayRecommendation(readiness: 0, readinessLabel: "--", workoutTitle: "Rest Day", distance: "--",
                                                pace: pace, elevation: "--", coachMessage: ""),
            workout: workout
        )
    }

    func testThePlanCardStandsAloneWhenThereIsNoPlan() {
        for card in [PlanGenerationCard.generating, .retry, .buildMissingPlan] {
            XCTAssertTrue(card.replacesWorkout(.noPlan), "\(card)")
            for kind in [TodayResolvedStateKind.plannedToday, .completedToday, .upNext, .restDay] {
                XCTAssertFalse(card.replacesWorkout(kind), "\(card) must not hide a real \(kind)")
            }
        }
    }

    func testAnUnknownPaceAndTimeAreLeftOut() {
        for unknown in ["--:--", "", "GPS"] {
            let model = display(workout("5 km"), pace: unknown)
            XCTAssertNil(model.targetPace, unknown)
            XCTAssertNil(model.duration, unknown)
        }
        for kind in [WorkoutKind.tempo, .intervals, .long, .recovery] {
            XCTAssertNil(display(workout("5 km", kind: kind)).duration, "\(kind)")
        }
    }

    func testKnownNumbersStay() {
        let timed = display(workout("5 km", minutes: 30))
        XCTAssertEqual(timed.duration, "~30 min")
        XCTAssertEqual(timed.targetPace, "6:00 /km")
        let paced = display(workout("3 km", kind: .long, pace: 440))
        XCTAssertEqual(paced.duration, "~22 min")
        XCTAssertEqual(paced.targetPace, "7:20 /km")
    }

    func testRepeatsDoNotGetATotalTimeFromTheirPace() {
        XCTAssertNil(display(workout("8 x 400m", kind: .intervals, pace: 285)).duration, "recoveries are not in the pace")
    }

    func testChipsLeaveOutWhatIsUnknown() {
        XCTAssertEqual(display(workout("5 km")).chips(fromCoach: false), ["5 km", "Easy"])
        XCTAssertEqual(display(workout("Rest")).chips(fromCoach: false), ["Easy"], "no \"--\" chip")
        XCTAssertEqual(display(workout("5 km", minutes: 30)).chips(fromCoach: true), ["5 km", "6:00 /km", "~30 min"])
        XCTAssertEqual(display(workout("5 km")).chips(fromCoach: true), ["5 km"])
    }

    func testStepsNeverNameAPaceThePlanDoesNotHave() throws {
        for kind in [WorkoutKind.easy, .tempo, .intervals, .long, .parkrun] {
            let steps = try XCTUnwrap(StructuredWorkoutFactory.makeSteps(for: workout("5 km", kind: kind)))
            for step in steps { XCTAssertFalse(step.target.contains("/km"), "\(kind): \(step.target)") }
        }
        let paced = try XCTUnwrap(StructuredWorkoutFactory.makeSteps(for: workout("5 km", pace: 360)))
        XCTAssertTrue(paced.contains { $0.target == "6:00 /km" })
    }
}
