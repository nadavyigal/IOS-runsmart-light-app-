import XCTest
@testable import IOS_RunSmart_app

/// F28 (1.3.3): a coach's "Long Run 3 km" at 7:30 /km said "70-90 min", and its note was printed twice.
@MainActor
final class WorkoutDetailFactsTests: XCTestCase {
    private func workout(_ distance: String, kind: WorkoutKind = .long, detail: String = "", minutes: Int? = nil, pace: Int? = nil) -> WorkoutSummary {
        WorkoutSummary(id: UUID(), scheduledDate: Date(), planID: nil, weekday: "", date: "", kind: kind, title: "Run",
                       distance: distance, detail: detail, isToday: true, isComplete: false,
                       durationMinutes: minutes, targetPaceSecondsPerKm: pace)
    }

    func testTimeComesFromDistanceAndPace() {
        XCTAssertEqual(WorkoutDetailFacts.chips(for: workout("3 km", pace: 440)), ["3 km", "~22 min", "7:20 /km"])
    }

    func testAPlannedTimeIsShownAsWritten() {
        XCTAssertEqual(WorkoutDetailFacts.chips(for: workout("10 km", minutes: 70, pace: 420)), ["10 km", "70 min", "7:00 /km"])
        XCTAssertEqual(WorkoutDetailFacts.chips(for: workout("45 min", kind: .strength, minutes: 45)).prefix(1), ["45 min"])
    }

    func testAnUnknownTimeIsHidden() {
        for kind in [WorkoutKind.easy, .tempo, .intervals, .hills, .long, .race, .recovery, .strength] {
            let chips = WorkoutDetailFacts.chips(for: workout("6 km", kind: kind))
            XCTAssertEqual(chips, ["6 km", TrainingMetrics.effortLabel(for: kind)], "\(kind)")
        }
    }

    /// "45 min" is not 45 km, and repeats leave out the recoveries.
    func testNoPaceComesFromATimeOrFromRepeats() {
        XCTAssertNil(StructuredWorkoutFactory.derivedPaceLabel(workout: workout("45 min", kind: .strength, minutes: 45)))
        XCTAssertNil(StructuredWorkoutFactory.derivedPaceLabel(workout: workout("8 x 400m", kind: .intervals, minutes: 40)))
        XCTAssertEqual(WorkoutDetailFacts.chips(for: workout("45 min", kind: .strength, minutes: 45)),
                       ["45 min", TrainingMetrics.effortLabel(for: .strength)])
        XCTAssertEqual(StructuredWorkoutFactory.derivedPaceLabel(workout: workout("6 km", minutes: 36)), "6:00 /km")
    }

    func testTheNoteIsPrintedOnce() throws {
        let note = "Long run · 3 km\n\nWalk breaks are fine. Keep it slow."
        let row = workout("3 km", detail: note, pace: 440)
        let steps = try XCTUnwrap(StructuredWorkoutFactory.makeSteps(for: row))
        let printed = steps.map { WorkoutDetailFacts.note(of: $0, in: row) }
        XCTAssertFalse(printed.contains(note), "the note is already under the title")
        XCTAssertTrue(printed.contains("Start softer than you think"), "a step's own note stays")
    }
}
