import XCTest
@testable import IOS_RunSmart_app

/// F11 (1.3.3): "Save to Training Plan" offered 27 Dec and saved a second long run on 25 Dec.
/// The label "27 Dec" was not readable to the app, and the run was in the plan already.
@MainActor
final class SuggestedWorkoutTests: XCTestCase {
    private var calendar: Calendar { .current }

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: Date()))!
    }

    private func workout(on date: Date, _ distance: String = "10 km", kind: WorkoutKind = .long, title: String = "Long Run") -> WorkoutSummary {
        WorkoutSummary(id: UUID(), scheduledDate: date, planID: nil, weekday: "", date: "", kind: kind, title: title,
                       distance: distance, detail: "", isToday: false, isComplete: false)
    }

    private func run() -> RecordedRun {
        RecordedRun(id: UUID(), providerActivityID: nil, source: .runSmart, startedAt: Date().addingTimeInterval(-3_600), endedAt: Date(),
                    distanceMeters: 5_000, movingTimeSeconds: 1_800, averagePaceSecondsPerKm: 360, averageHeartRateBPM: nil,
                    routePoints: [], syncedAt: nil)
    }

    func testDayFirstLabelsAreRead() {
        let target = day(3)
        let posix = Locale(identifier: "en_US_POSIX")
        for format in ["d MMM", "d MMMM", "d MMM yyyy", "EEE d MMM", "EEE, d MMM", "MMM d", "MMM d, yyyy"] {
            let formatter = DateFormatter()
            formatter.locale = posix
            formatter.dateFormat = format
            let label = formatter.string(from: target)
            XCTAssertEqual(TrainingPlanRepository.suggestedWorkoutDate(label), target, label)
        }
        XCTAssertEqual(TrainingPlanRepository.suggestedWorkoutDate(target.formatted(date: .abbreviated, time: .omitted)), target)
        let weekday = DateFormatter()
        weekday.locale = posix
        weekday.dateFormat = "EEEE"
        XCTAssertEqual(TrainingPlanRepository.suggestedWorkoutDate(weekday.string(from: target)), target, "a weekday alone is the next one")
    }

    func testTheDateItselfBeatsItsText() {
        let target = day(3)
        let suggestion = StructuredNextWorkout(
            title: "Long Run", dateLabel: "whenever", distance: "10 km", target: nil, notes: nil,
            scheduledDate: CoachReadDay.iso(target, calendar: calendar)
        )
        XCTAssertEqual(TrainingPlanRepository.suggestedWorkoutDate(for: suggestion), target)
        XCTAssertEqual(TrainingPlanRepository.suggestedWorkoutDate(for: StructuredNextWorkout(title: "Easy", dateLabel: "today")), day(0))
    }

    func testTheReportsOwnSuggestionIsThePlansNextRunSoThereIsNothingToSave() throws {
        let next = workout(on: day(3))
        let report = SupabaseRunSmartServices.fallbackRunReport(for: run(), recentRuns: [], upcomingWorkouts: [next])
        let suggestion = try XCTUnwrap(report.structuredNextWorkout)
        XCTAssertEqual(suggestion.plannedWorkoutID, next.id)
        XCTAssertEqual(suggestion.scheduledDate, CoachReadDay.iso(next.scheduledDate, calendar: calendar))
        XCTAssertTrue(suggestion.isAlreadyInPlan)
        XCTAssertNil(suggestion.notes, "no words about how the app made it")
        let card = PostRunLearningCardModel.make(run: run(), outcome: nil, report: report, activePlan: nil)
        XCTAssertEqual(card.action, .unavailable("Your next run is already in your plan."), "this card is about the run just done")
    }

    func testAnEmptyTargetGetsNoRow() {
        for target in ["", "  \n", nil] as [String?] {
            XCTAssertNil(StructuredNextWorkout(title: "Long Run", target: target).displayTarget)
        }
        XCTAssertEqual(StructuredNextWorkout(title: "Long Run", target: "Easy").displayTarget, "Easy")
    }

    func testAnAISuggestionThatRepeatsThePlanIsRecognised() {
        let planned = workout(on: day(3))
        let date = CoachReadDay.iso(day(3), calendar: calendar)
        let same = StructuredNextWorkout(title: "Long run", dateLabel: date, distance: "10.0 km")
        XCTAssertEqual(same.matched(to: [workout(on: day(1), "5 km", kind: .easy), planned]).plannedWorkoutID, planned.id)
        let otherDay = StructuredNextWorkout(title: "Long run", dateLabel: CoachReadDay.iso(day(4), calendar: calendar), distance: "10.0 km")
        XCTAssertFalse(otherDay.matched(to: [planned]).isAlreadyInPlan)
        let otherRun = StructuredNextWorkout(title: "Easy run", dateLabel: date, distance: "4 km")
        XCTAssertFalse(otherRun.matched(to: [planned]).isAlreadyInPlan)
        let noDate = StructuredNextWorkout(title: "Long run", dateLabel: nil, distance: "10 km")
        XCTAssertFalse(noDate.matched(to: [planned]).isAlreadyInPlan, "no date, no claim")
        let vague = StructuredNextWorkout(title: "Long run", dateLabel: "soon", distance: "10 km")
        XCTAssertFalse(vague.matched(to: [workout(on: day(1))]).isAlreadyInPlan, "an unreadable date is not tomorrow")
    }

    func testReportsSavedBeforeThisVersionStillOpen() throws {
        let old = try JSONDecoder().decode(StructuredNextWorkout.self, from: Data("""
        {"title":"Long Run","dateLabel":"27 Dec 2026","distance":"10 km","target":"easy",
         "notes":"Recommended from deterministic CoachRunner report fallback."}
        """.utf8))
        XCTAssertNil(old.scheduledDate)
        XCTAssertTrue(old.isAlreadyInPlan, "that note was only written for the plan's own next run")
        XCTAssertNil(old.displayNotes)
        let ai = try JSONDecoder().decode(StructuredNextWorkout.self, from: Data(#"{"title":"Easy 6 km","notes":"Keep it easy."}"#.utf8))
        XCTAssertFalse(ai.isAlreadyInPlan)
        XCTAssertEqual(ai.displayNotes, "Keep it easy.")
    }

    func testSavingTheSameRunTwiceDoesNotAddASecondOne() throws {
        func row(_ date: String, _ type: String, _ km: Double) throws -> DBWorkout {
            try JSONDecoder().decode(DBWorkout.self, from: Data("""
            {"id":"\(UUID())","plan_id":"\(UUID())","week":1,"day":"Sun","type":"\(type)","distance":\(km),
             "completed":false,"scheduled_date":"\(date)"}
            """.utf8))
        }
        let rows = try [row("2026-12-27", "long", 10), row("2026-12-28", "easy", 5)]
        XCTAssertTrue(TrainingPlanRepository.planAlreadyHas(date: "2026-12-27", type: "long", distance: 10, in: rows))
        XCTAssertFalse(TrainingPlanRepository.planAlreadyHas(date: "2026-12-25", type: "long", distance: 10, in: rows))
        XCTAssertFalse(TrainingPlanRepository.planAlreadyHas(date: "2026-12-27", type: "easy", distance: 4, in: rows))
    }

    /// "Saved to Plan" showed while the plan still had the other distance.
    func testAnotherDistanceIsAnotherRun() throws {
        let row = try JSONDecoder().decode(DBWorkout.self, from: Data("""
        {"id":"\(UUID())","plan_id":"\(UUID())","week":1,"day":"Sun","type":"easy","distance":3,
         "completed":false,"scheduled_date":"2026-12-27"}
        """.utf8))
        XCTAssertFalse(TrainingPlanRepository.planAlreadyHas(date: "2026-12-27", type: "easy", distance: 8, in: [row]))
        XCTAssertTrue(TrainingPlanRepository.planAlreadyHas(date: "2026-12-27", type: "easy", distance: 3.1, in: [row]))
        let date = CoachReadDay.iso(day(2), calendar: calendar)
        let planned = workout(on: day(2), "3 km", kind: .easy)
        XCTAssertFalse(StructuredNextWorkout(title: "Easy 8 km", dateLabel: date).matched(to: [planned]).isAlreadyInPlan)
        XCTAssertTrue(StructuredNextWorkout(title: "Easy run", dateLabel: date).matched(to: [planned]).isAlreadyInPlan, "no distance to compare")
        let timed = workout(on: day(2), "45 min", kind: .easy)
        XCTAssertTrue(StructuredNextWorkout(title: "Easy 8 km", dateLabel: date).matched(to: [timed]).isAlreadyInPlan, "45 min is not 45 km")
    }

    /// A saved report kept saying "already in your plan" after the runner removed that workout.
    func testTheClaimIsDroppedWhenThePlanNoLongerHasTheRun() {
        let id = UUID()
        var suggestion = StructuredNextWorkout(title: "Long Run", distance: "10 km")
        suggestion.plannedWorkoutID = id
        XCTAssertTrue(suggestion.checked(against: [id, UUID()]).isAlreadyInPlan)
        XCTAssertFalse(suggestion.checked(against: [UUID()]).isAlreadyInPlan)
        XCTAssertTrue(suggestion.checked(against: nil).isAlreadyInPlan, "no plan on the phone to check against")
    }

    func testAnOldLabelWithoutAYearIsNotNextDecember() throws {
        let january = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 1, day: 2)))
        XCTAssertNil(TrainingPlanRepository.parsedWorkoutDate("Dec 31", now: january))
        XCTAssertEqual(TrainingPlanRepository.parsedWorkoutDate("4 Jan", now: january), calendar.date(from: DateComponents(year: 2027, month: 1, day: 4)))
        let december = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 30)))
        XCTAssertEqual(TrainingPlanRepository.parsedWorkoutDate("2 Jan", now: december), january)
    }
}
