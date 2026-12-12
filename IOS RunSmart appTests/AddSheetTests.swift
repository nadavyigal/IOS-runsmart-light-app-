import XCTest
import Supabase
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
        func row(_ type: String, locked: Bool = false, completed: Bool = false) throws -> DBWorkout {
            let payload: [String: Any] = [
                "id": UUID().uuidString, "plan_id": planID.uuidString, "week": 1, "day": "Mon", "type": type,
                "distance": 0, "completed": completed, "scheduled_date": "2026-12-08", "locked": locked,
            ]
            return try JSONDecoder().decode(DBWorkout.self, from: JSONSerialization.data(withJSONObject: payload))
        }
        XCTAssertEqual(TrainingPlanRepository.ownWorkoutSlot([]), .new)
        let rest = try row("rest")
        XCTAssertEqual(TrainingPlanRepository.ownWorkoutSlot([rest]), .fillRest(rest.id))
        XCTAssertEqual(TrainingPlanRepository.ownWorkoutSlot([try row("rest", locked: true)]), .taken, "a coach's rest day stays")
        XCTAssertEqual(TrainingPlanRepository.ownWorkoutSlot([try row("rest", completed: true)]), .taken, "a rest row a run already completed stays")
        XCTAssertEqual(TrainingPlanRepository.ownWorkoutSlot([try row("easy")]), .taken)
        XCTAssertEqual(TrainingPlanRepository.ownWorkoutSlot([rest, try row("easy")]), .taken)
    }

    func testRunLogDraftSurvivesModeSwitches() {
        let model = AddSheetModel(mode: .log, own: ownModel(.saved))
        model.log.distanceKm = 12
        model.log.notes = "Hills loop"
        model.mode = .plan
        model.mode = .log
        XCTAssertEqual(model.log.distanceKm, 12)
        XCTAssertEqual(model.log.notes, "Hills loop")
        XCTAssertTrue(model.hasChanges, "an unsaved run log asks before closing")
    }

    func testEveryRetainedDraftCountsBeforeClosing() {
        let model = AddSheetModel.coach(services: DemoRunSmartServices(), context: coachContext(), date: today, today: today)
        XCTAssertFalse(model.hasChanges)
        model.athlete?.draft.distanceText = "9"
        model.recipient = .me
        XCTAssertTrue(model.hasChanges, "the athlete edit still counts while Me is shown")

        let runner = AddSheetModel(mode: .plan, own: ownModel(.saved))
        runner.own.draft.distanceText = "7"
        runner.mode = .log
        XCTAssertTrue(runner.hasChanges, "the plan edit still counts while Log a run is shown")
    }

    func testSavedRunLogIsNotAnUnsavedChange() {
        let draft = AddRunLogDraft(date: today)
        draft.distanceKm = 8
        XCTAssertTrue(draft.hasChanges)
        draft.savedRun = RecordedRun(id: UUID(), source: .runSmart, startedAt: today, endedAt: today.addingTimeInterval(1800),
                                     distanceMeters: 8000, movingTimeSeconds: 1800, averagePaceSecondsPerKm: 225, routePoints: [])
        XCTAssertFalse(draft.hasChanges)
        draft.notes = "again"
        XCTAssertNil(draft.savedRun, "an edit after saving is a new run")
        XCTAssertTrue(draft.hasChanges)
    }

    func testSavedRunLogCannotBeSavedAgainUntilEdited() {
        let run = RecordedRun(id: UUID(), source: .runSmart, startedAt: today, endedAt: today.addingTimeInterval(1800),
                              distanceMeters: 5000, movingTimeSeconds: 1800, averagePaceSecondsPerKm: 360, routePoints: [])
        let draft = AddRunLogDraft(date: today)
        XCTAssertTrue(draft.canSave)
        draft.isSaving = true
        XCTAssertFalse(draft.canSave, "no second save while one is running")
        draft.finishSave(run, revision: draft.revision)
        XCTAssertFalse(draft.canSave, "a second tap after saving would log a duplicate run")
        draft.durationMinutes = 35
        XCTAssertTrue(draft.canSave, "an edit after saving is a new run")
    }

    func testFailedRunLogSaveCanBeRetried() {
        let draft = AddRunLogDraft(date: today)
        draft.isSaving = true
        draft.finishSave(nil, revision: draft.revision)
        XCTAssertTrue(draft.canSave)
    }

    func testEditDuringRunLogSaveStaysUnsaved() {
        let run = RecordedRun(id: UUID(), source: .runSmart, startedAt: today, endedAt: today.addingTimeInterval(1800),
                              distanceMeters: 8000, movingTimeSeconds: 1800, averagePaceSecondsPerKm: 225, routePoints: [])
        let unchanged = AddRunLogDraft(date: today)
        unchanged.distanceKm = 8
        unchanged.isSaving = true
        unchanged.finishSave(run, revision: unchanged.revision)
        XCTAssertEqual(unchanged.savedRun?.id, run.id, "an unchanged draft gets its confirmation")
        XCTAssertFalse(unchanged.isSaving)
        XCTAssertFalse(unchanged.hasChanges)

        let edited = AddRunLogDraft(date: today)
        edited.distanceKm = 8
        edited.isSaving = true
        let revisionAtSave = edited.revision
        edited.distanceKm = 10
        edited.finishSave(run, revision: revisionAtSave)
        XCTAssertNil(edited.savedRun, "the 8 km save does not confirm the 10 km draft")
        XCTAssertFalse(edited.isSaving)
        XCTAssertTrue(edited.hasChanges, "Cancel still asks before dropping the 10 km draft")
    }

    func testRestFillCountsOnlyWhenTheRowTookTheNewType() throws {
        func row(_ type: String) throws -> DBWorkout {
            let payload: [String: Any] = [
                "id": UUID().uuidString, "plan_id": UUID().uuidString, "week": 1, "day": "Mon", "type": type,
                "distance": 0, "completed": false, "scheduled_date": "2026-12-08",
            ]
            return try JSONDecoder().decode(DBWorkout.self, from: JSONSerialization.data(withJSONObject: payload))
        }
        XCTAssertTrue(TrainingPlanRepository.fillApplied([try row("easy")], type: "easy"))
        XCTAssertFalse(TrainingPlanRepository.fillApplied([], type: "easy"), "the row stopped being rest first")
        XCTAssertFalse(TrainingPlanRepository.fillApplied([try row("rest")], type: "easy"), "a coach lock kept the rest day")
    }

    /// `athlete_add_own_workout` statuses to the sheet's result; unknown text and not_owner fail.
    func testOwnWorkoutRPCStatusMapping() {
        XCTAssertEqual(TrainingPlanRepository.ownWorkoutResult(status: "saved"), .saved)
        XCTAssertEqual(TrainingPlanRepository.ownWorkoutResult(status: "date_taken"), .dayTaken)
        XCTAssertEqual(TrainingPlanRepository.ownWorkoutResult(status: "no_plan"), .noPlan)
        XCTAssertEqual(TrainingPlanRepository.ownWorkoutResult(status: "not_owner"), .failed)
        XCTAssertEqual(TrainingPlanRepository.ownWorkoutResult(status: "later_status"), .failed)
        XCTAssertEqual(TrainingPlanRepository.ownWorkoutResult(status: ""), .failed)
    }

    /// Only a missing function (migration not applied) sends the save down the client path.
    func testOwnWorkoutFallsBackOnlyWhenTheFunctionIsMissing() {
        XCTAssertTrue(TrainingPlanRepository.ownWorkoutUsesClientPath(
            after: PostgrestError(code: "PGRST202", message: "Could not find the function public.athlete_add_own_workout")))
        XCTAssertFalse(TrainingPlanRepository.ownWorkoutUsesClientPath(after: PostgrestError(code: "P0001", message: "date_taken")))
        XCTAssertFalse(TrainingPlanRepository.ownWorkoutUsesClientPath(after: PostgrestError(code: "22023", message: "invalid_workout")))
        XCTAssertFalse(TrainingPlanRepository.ownWorkoutUsesClientPath(after: PostgrestError(code: "42501", message: "not authenticated")))
        XCTAssertFalse(TrainingPlanRepository.ownWorkoutUsesClientPath(after: URLError(.notConnectedToInternet)))
    }

    /// The RPC gets the draft's fields under the function's parameter names, nulls written out.
    func testOwnWorkoutRPCParamsCarryTheDraft() throws {
        let planID = UUID()
        let create = CoachCreateWorkoutParams(
            p_athlete: UUID(), p_id: UUID(), p_date: "2026-12-08", p_type: "tempo", p_distance: 8.5,
            p_duration: nil, p_pace: 300, p_notes: "own tempo", p_workout_structure: nil, p_intensity: nil)
        let params = AthleteAddOwnWorkoutParams(planID: planID, create: create)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(params)) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["p_plan_id", "p_date", "p_type", "p_distance", "p_duration", "p_pace", "p_notes"])
        XCTAssertEqual(json["p_plan_id"] as? String, planID.uuidString)
        XCTAssertEqual(json["p_date"] as? String, "2026-12-08")
        XCTAssertEqual(json["p_type"] as? String, "tempo")
        XCTAssertEqual(json["p_distance"] as? Double, 8.5)
        XCTAssertTrue(json["p_duration"] is NSNull, "a missing duration is sent as null, not left out")
        XCTAssertEqual(json["p_pace"] as? Int, 300)
        XCTAssertEqual(json["p_notes"] as? String, "own tempo")
    }

    func testRestFillClearsTheOldPrescription() throws {
        let fill = DBOwnWorkoutFill(type: "easy", distance: 5, duration: nil, pace: nil, notes: "")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(fill)) as? [String: Any])
        for key in ["duration", "pace", "workout_structure", "intensity"] {
            XCTAssertTrue(json[key] is NSNull, "\(key) must be written as null")
        }
        XCTAssertEqual(json["type"] as? String, "easy")
    }
}
