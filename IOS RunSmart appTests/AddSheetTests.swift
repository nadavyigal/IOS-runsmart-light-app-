import XCTest
@testable import IOS_RunSmart_app

/// P4.6: the one Add sheet.
@MainActor
final class AddSheetTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }
    private let today = Date(timeIntervalSince1970: 1_796_000_000)

    private func coachContext() -> CoachAddWorkoutContext {
        CoachAddWorkoutContext(athleteID: UUID(), athleteName: "Yoni", calendar: calendar, takenDates: [],
                               needsLatestApp: false, onFinish: { _ in })
    }

    private func ownModel(_ result: OwnWorkoutSaveResult, saved: ((CoachWorkoutDraft) -> Void)? = nil) -> CoachWorkoutEditorModel {
        CoachWorkoutEditorModel(ownPlanFrom: today, today: today, calendar: calendar) { draft in
            saved?(draft)
            return result
        }
    }

    func testRunnerSheetHasNoForPickerAndStartsOnLogARun() {
        let model = AddSheetModel(mode: .log, own: ownModel(.saved))
        XCTAssertFalse(model.showsForPicker)
        XCTAssertTrue(model.showsModePicker)
        XCTAssertEqual(model.mode, .log)
        XCTAssertEqual(model.recipient, .me)
    }

    func testCoachSheetStartsOnTheAthleteAndLogARunIsForMeOnly() {
        let model = AddSheetModel.coach(services: DemoRunSmartServices(), context: coachContext(), date: today, today: today)
        XCTAssertTrue(model.showsForPicker)
        XCTAssertEqual(model.athleteName, "Yoni")
        XCTAssertEqual(model.recipient, .athlete)
        XCTAssertEqual(model.mode, .plan)
        XCTAssertFalse(model.showsModePicker, "no Log a run for an athlete")
        XCTAssertFalse(model.plan.isOwnPlan)

        model.recipient = .me
        XCTAssertTrue(model.showsModePicker)
        XCTAssertTrue(model.plan.isOwnPlan)
        model.mode = .log

        model.recipient = .athlete
        XCTAssertEqual(model.mode, .plan, "picking the athlete leaves Log a run")
    }

    func testOwnPlanFormHasNoRestAndNoAthleteCopy() {
        let model = ownModel(.saved)
        XCTAssertEqual(model.kinds, [.easy, .long, .tempo, .intervals, .hill, .recovery, .race])
        XCTAssertEqual(model.noteLabel, "Note")
        XCTAssertEqual(model.title, "Plan a workout")
        XCTAssertTrue(model.isToday)
        XCTAssertFalse(model.showsTodayWarning)
    }

    func testOwnPlanSaveSendsTheDraftAndMapsEachOutcome() async {
        var sent: CoachWorkoutDraft?
        let model = ownModel(.saved) { sent = $0 }
        model.draft.kind = .hill
        model.draft.distanceText = "8"
        let result = await model.save()
        XCTAssertEqual(result, .saved)
        XCTAssertEqual(sent?.kind, .hill)
        let params = sent?.params(athleteID: UUID(), workoutID: UUID(), calendar: calendar)
        XCTAssertEqual(params?.p_type, "hill")
        XCTAssertEqual(params?.p_distance, 8)

        let outcomes: [(OwnWorkoutSaveResult, String)] = [
            (.noPlan, AddSheetCopy.noPlan),
            (.dayTaken, CoachWorkoutCopy.dateTaken),
            (.failed, CoachWorkoutCopy.couldNotSave),
        ]
        for (outcome, message) in outcomes {
            let failing = ownModel(outcome)
            let failed = await failing.save()
            XCTAssertNil(failed, "\(outcome) keeps the sheet open")
            XCTAssertEqual(failing.serverMessage, message)
        }
    }

    func testOwnPlanRefusesAPastDay() async {
        var called = false
        let model = ownModel(.saved) { _ in called = true }
        model.draft.date = calendar.date(byAdding: .day, value: -1, to: today)!
        XCTAssertFalse(model.canSave)
        let result = await model.save()
        XCTAssertNil(result)
        XCTAssertFalse(called)
    }

    func testOwnWorkoutDayRules() throws {
        let planID = UUID()
        func row(_ type: String, locked: Bool = false) throws -> DBWorkout {
            let payload: [String: Any] = [
                "id": UUID().uuidString, "plan_id": planID.uuidString, "week": 1, "day": "Mon", "type": type,
                "distance": 0, "completed": false, "scheduled_date": "2026-12-08", "locked": locked,
            ]
            return try JSONDecoder().decode(DBWorkout.self, from: JSONSerialization.data(withJSONObject: payload))
        }
        XCTAssertEqual(TrainingPlanRepository.ownWorkoutSlot([]), .new)
        let rest = try row("rest")
        XCTAssertEqual(TrainingPlanRepository.ownWorkoutSlot([rest]), .fillRest(rest.id))
        XCTAssertEqual(TrainingPlanRepository.ownWorkoutSlot([try row("rest", locked: true)]), .taken, "a coach's rest day stays")
        XCTAssertEqual(TrainingPlanRepository.ownWorkoutSlot([try row("easy")]), .taken)
        XCTAssertEqual(TrainingPlanRepository.ownWorkoutSlot([rest, try row("easy")]), .taken)
    }
}
