import Supabase
import XCTest
@testable import IOS_RunSmart_app

/// C8.4: coach edits, moves and deletes upcoming workouts. Covers the v2 read and its v1 fallback,
/// the edit prefill and update parameters (AC1), the B6 move rules (AC2), delete and group copy
/// (AC3), the 5 s hold and undo (AC4), B11 Load latest / Keep mine (AC5), the completed-meanwhile
/// copy (AC6) and the athlete's tags and 48 h pill (AC7).
@MainActor
final class CoachWorkoutEditTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Jerusalem")!
        return calendar
    }()

    private var today: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 10))! }
    private func iso(_ offset: Int) -> String {
        CoachReadDay.iso(calendar.date(byAdding: .day, value: offset, to: today)!, calendar: calendar)
    }

    private let athleteID = UUID()
    private let coachID = UUID()

    private func row(_ offset: Int, type: String = "easy", distance: Double = 5, minutes: Int? = nil, pace: Int? = nil,
                     notes: String? = nil, source: String? = "ai", revision: Int? = 0, completed: Bool = false,
                     structure: String? = nil, intensity: String? = nil) -> CoachWorkoutSummary {
        CoachWorkoutSummary(id: UUID(), athleteID: athleteID, planID: UUID(), scheduledDate: iso(offset), type: type,
                            plannedDistance: distance, plannedDurationMinutes: minutes, targetPace: pace,
                            completed: completed, notes: notes, source: source, locked: source == "coach",
                            coachRevision: revision, workoutStructure: structure, intensity: intensity)
    }

    // MARK: v2 read

    func testV2ReadDecodesLockColumnsAndStructureAsText() throws {
        let payload = """
        {"id":"30000000-0000-4000-8000-0000000000B1","athlete_id":"BBBBBBBB-0000-4000-8000-00000000000B",
         "plan_id":"10000000-0000-4000-8000-0000000000B1","scheduled_date":"2026-12-05","type":"intervals",
         "planned_distance":8,"planned_duration_minutes":null,"target_pace":240,"completed":false,
         "completed_at":null,"actual_distance_km":null,"actual_duration_minutes":null,"actual_pace":null,
         "notes":"Track","source":"coach","locked":true,"coach_edited":true,"coach_revision":3,
         "workout_structure":{"steps":[{"kind":"run"}]},"intensity":"vo2max","athlete_change":null,"original_date":null}
        """
        let workout = try JSONDecoder().decode(CoachWorkoutSummary.self, from: Data(payload.utf8))
        XCTAssertEqual(workout.coachRevision, 3)
        XCTAssertTrue(workout.locked)
        XCTAssertTrue(workout.coachEdited)
        XCTAssertTrue(workout.isCoachSet)
        XCTAssertTrue(workout.isEditable)
        XCTAssertEqual(workout.intensity, "vo2max")
        let structure = try XCTUnwrap(workout.workoutStructure)
        XCTAssertTrue(structure.contains("\"steps\""))
    }

    func testV1RowHasNoRevisionSoItIsReadOnly() throws {
        let payload = """
        {"id":"30000000-0000-4000-8000-0000000000B1","athlete_id":"BBBBBBBB-0000-4000-8000-00000000000B",
         "plan_id":"10000000-0000-4000-8000-0000000000B1","scheduled_date":"2026-12-05","type":"easy",
         "planned_distance":5,"completed":false}
        """
        let workout = try JSONDecoder().decode(CoachWorkoutSummary.self, from: Data(payload.utf8))
        XCTAssertNil(workout.coachRevision)
        XCTAssertFalse(workout.isEditable)
        XCTAssertFalse(workout.locked)
    }

    func testReadServiceFallsBackToV1OnceWhenV2IsMissing() async throws {
        let client = V2Client(v2Failure: PostgrestError(code: "PGRST202", message: "Could not find the function"))
        let availability = CoachReadV2Availability()
        let service = CoachReadService(client: client, v2: availability)
        _ = try await service.workouts(from: today, to: today, athleteIDs: nil, calendar: calendar)
        _ = try await service.workouts(from: today, to: today, athleteIDs: nil, calendar: calendar)
        XCTAssertEqual(client.v2Calls, 1, "after one PGRST202 the launch reads v1 only")
        XCTAssertEqual(client.v1Calls, 2)
        XCTAssertTrue(availability.isMissing)
    }

    func testReadServiceUsesV2AndDoesNotHideOtherErrors() async throws {
        let client = V2Client(v2Failure: nil)
        let service = CoachReadService(client: client, v2: CoachReadV2Availability())
        _ = try await service.workouts(from: today, to: today, athleteIDs: nil, calendar: calendar)
        XCTAssertEqual(client.v2Calls, 1)
        XCTAssertEqual(client.v1Calls, 0)

        let failing = V2Client(v2Failure: URLError(.notConnectedToInternet))
        do {
            _ = try await CoachReadService(client: failing, v2: CoachReadV2Availability())
                .workouts(from: today, to: today, athleteIDs: nil, calendar: calendar)
            XCTFail("a network error must not fall back to v1")
        } catch {}
        XCTAssertEqual(failing.v1Calls, 0)
    }

    // MARK: AC1: edit prefill and update parameters

    func testEditPrefillsFromC82NotesWithoutRepeatingTheSummary() {
        let workout = row(2, type: "tempo", distance: 8, pace: 300,
                          notes: "Tempo run · 8 km · 4:50–5:10 /km\n\nStay relaxed", source: "coach", revision: 1)
        let draft = CoachWorkoutDraft(workout: workout, calendar: calendar)
        XCTAssertEqual(draft.kind, .tempo)
        XCTAssertEqual(draft.target, .distance)
        XCTAssertEqual(draft.distanceText, "8")
        XCTAssertTrue(draft.usesPace)
        XCTAssertEqual(draft.paceFrom, 290)
        XCTAssertEqual(draft.paceTo, 310)
        XCTAssertEqual(draft.note, "Stay relaxed")
        XCTAssertEqual(CoachReadDay.iso(draft.date, calendar: calendar), iso(2))
    }

    func testEditPrefillsTimeTargetAndKeepsAIWordsAsTheNote() {
        let workout = row(1, type: "long", distance: 0, minutes: 90, notes: "Keep it conversational")
        let draft = CoachWorkoutDraft(workout: workout, calendar: calendar)
        XCTAssertEqual(draft.target, .time)
        XCTAssertEqual(draft.minutesText, "90")
        XCTAssertFalse(draft.usesPace)
        XCTAssertEqual(draft.note, "Keep it conversational")
    }

    func testEditKeepsAnUnknownMenuTypeAndOffersIt() {
        let workout = row(1, type: "fartlek", distance: 6)
        let model = CoachWorkoutEditorModel(athleteID: athleteID, athleteName: "Yoni",
                                            edit: CoachWorkoutEditTarget(workout: workout, reload: { nil }),
                                            today: today, calendar: calendar, service: MockCoachWorkoutService(),
                                            coachID: { [coachID] in coachID })
        XCTAssertEqual(model.draft.kind, .fartlek)
        XCTAssertTrue(model.kinds.contains(.fartlek))
        XCTAssertFalse(CoachWorkoutKind.menu.contains(.fartlek))
    }

    func testUpdateKeepsStepsOnlyWhileTypeAndTargetAreUnchanged() {
        let workout = row(3, type: "intervals", distance: 8, pace: 240, structure: #"{"steps":[]}"#, intensity: "vo2max")
        var draft = CoachWorkoutDraft(workout: workout, calendar: calendar)
        draft.note = "New note"
        var params = draft.updateParams(workoutID: workout.id, revision: 0, calendar: calendar)
        XCTAssertEqual(params.p_workout_structure, #"{"steps":[]}"#)
        XCTAssertEqual(params.p_intensity, "vo2max")

        draft.distanceText = "10"
        params = draft.updateParams(workoutID: workout.id, revision: 0, calendar: calendar)
        XCTAssertNil(params.p_workout_structure)
        XCTAssertNil(params.p_intensity)
    }

    func testUpdateParamsSendStructureAsObjectAndEveryKey() throws {
        let params = CoachUpdateWorkoutParams(p_id: UUID(), p_revision: 2, p_type: "easy", p_distance: 5, p_duration: nil,
                                              p_pace: nil, p_notes: "Easy run · 5 km", p_workout_structure: #"{"steps":[]}"#,
                                              p_intensity: nil)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(params)) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["p_id", "p_revision", "p_type", "p_distance", "p_duration", "p_pace", "p_notes",
                                          "p_workout_structure", "p_intensity"])
        XCTAssertTrue(object["p_workout_structure"] is [String: Any])
        XCTAssertTrue(object["p_duration"] is NSNull)
        XCTAssertEqual(object["p_revision"] as? Int, 2)
    }

    func testEditingAnAIWorkoutShowsTheTakeOverLineAndSendsTheRevision() async {
        let service = MockCoachWorkoutService()
        let workout = row(2, revision: 4)
        let model = editor(workout, service: service)
        XCTAssertTrue(model.showsTakeOverLine)
        XCTAssertEqual(CoachWorkoutCopy.takesOverAI, "Saving makes this your workout. \u{2068}CoachRunner\u{2069} won't change it.")
        XCTAssertTrue(model.title.hasPrefix("Edit "))
        model.draft.distanceText = "6"
        let result = await model.save()
        XCTAssertEqual(result, .saved)
        XCTAssertEqual(service.updates.first?.p_revision, 4)
        XCTAssertEqual(service.updates.first?.p_id, workout.id)
        XCTAssertEqual(service.updates.first?.p_distance, 6)
        XCTAssertTrue(service.created.isEmpty)
    }

    func testCoachRowHasNoTakeOverLine() {
        XCTAssertFalse(editor(row(2, source: "coach", revision: 1)).showsTakeOverLine)
    }

    func testAddingOnARestRowFillsThatRow() async {
        let service = MockCoachWorkoutService()
        let rest = row(4, type: "rest", distance: 0, revision: 2)
        let outbox = CoachWorkoutOutbox(defaults: UserDefaults(suiteName: "edit.\(UUID())")!,
                                        sessionCoachID: { [coachID] in coachID })
        let model = CoachWorkoutEditorModel(athleteID: athleteID, athleteName: "Yoni",
                                            date: calendar.date(byAdding: .day, value: 4, to: today)!, today: today,
                                            calendar: calendar, restRows: [iso(4): rest], service: service,
                                            outbox: outbox, coachID: { [coachID] in coachID })
        XCTAssertNil(model.errors[.date])
        let result = await model.save()
        XCTAssertEqual(result, .saved)
        XCTAssertEqual(service.updates.first?.p_id, rest.id)
        XCTAssertEqual(service.updates.first?.p_revision, 2)
        XCTAssertTrue(service.created.isEmpty)
    }

    // MARK: AC5: B11 conflict

    func testEditConflictOffersLoadLatestWhichDropsTheLocalEdit() async {
        let service = MockCoachWorkoutService()
        service.writeFailures = [PostgrestError(code: "40001", message: "edit_conflict")]
        let workout = row(2, revision: 1)
        var latest = row(2, distance: 12, revision: 2)
        latest = CoachWorkoutSummary(id: workout.id, athleteID: athleteID, planID: workout.planID,
                                     scheduledDate: workout.scheduledDate, type: "long", plannedDistance: 12,
                                     source: "coach", locked: true, coachRevision: 2)
        let model = editor(workout, service: service, reload: { [latest] in latest })
        model.draft.distanceText = "7"
        let first = await model.save()
        XCTAssertNil(first)
        XCTAssertTrue(model.conflict)
        XCTAssertFalse(model.canSave)
        XCTAssertEqual(CoachWorkoutError.editConflict.message(athlete: "Yoni"), "This workout changed on another phone.")

        await model.loadLatest()
        XCTAssertFalse(model.conflict)
        XCTAssertEqual(model.draft.kind, .long)
        XCTAssertEqual(model.draft.distanceText, "12")
        XCTAssertFalse(model.hasChanges)
        XCTAssertEqual(model.editing?.coachRevision, 2)
    }

    func testKeepMineSavesTheSameDraftAgainstTheLatestRevision() async {
        let service = MockCoachWorkoutService()
        service.writeFailures = [PostgrestError(code: "40001", message: "edit_conflict")]
        let workout = row(2, revision: 1)
        let latest = CoachWorkoutSummary(id: workout.id, athleteID: athleteID, planID: workout.planID,
                                         scheduledDate: workout.scheduledDate, type: "easy", plannedDistance: 5,
                                         source: "coach", locked: true, coachRevision: 5)
        let model = editor(workout, service: service, reload: { latest })
        model.draft.distanceText = "7"
        _ = await model.save()
        let result = await model.keepMine()
        XCTAssertEqual(result, .saved)
        XCTAssertEqual(service.updates.last?.p_revision, 5)
        XCTAssertEqual(service.updates.last?.p_distance, 7)
    }

    // MARK: AC6: the athlete ran it meanwhile

    func testCompletedMeanwhileShowsTheAlreadyRanCopy() async {
        let service = MockCoachWorkoutService()
        service.writeFailures = [PostgrestError(code: "P0001", message: "workout_not_editable")]
        let model = editor(row(1, revision: 0), service: service)
        model.draft.distanceText = "6"
        let result = await model.save()
        XCTAssertNil(result)
        XCTAssertEqual(model.serverMessage, "\u{2068}Yoni\u{2069} already ran this workout, so it can't be changed.")
    }

    func testErrorMapForTheC84Messages() {
        XCTAssertEqual(CoachWorkoutError.map(PostgrestError(code: "40001", message: "edit_conflict")), .editConflict)
        XCTAssertEqual(CoachWorkoutError.map(PostgrestError(code: "P0002", message: "workout_not_found")), .notFound)
        XCTAssertEqual(CoachWorkoutError.pastDay.forExistingWorkout(), .alreadyRan)
        XCTAssertEqual(CoachWorkoutError.pastDay.forExistingWorkout(newDateIsPast: true), .pastDay)
        XCTAssertEqual(CoachWorkoutError.dateTaken.forExistingWorkout(), .dateTaken)
    }

    // MARK: AC2: B5 / B6 move rules

    func testMoveTargetRules() {
        let mover = row(2, revision: 0)
        let occupant = row(4, type: "tempo", revision: 1)
        let rest = row(5, type: "rest", distance: 0, revision: 0)
        let done = row(6, completed: true)
        let v1Only = row(7, revision: nil)
        let rows = [mover, occupant, rest, done, v1Only]
        let todayISO = iso(0)
        XCTAssertEqual(CoachMoveTarget.resolve(moving: mover, toISO: iso(2), todayISO: todayISO, rows: rows), .unchanged)
        XCTAssertEqual(CoachMoveTarget.resolve(moving: mover, toISO: iso(3), todayISO: todayISO, rows: rows), .free)
        XCTAssertEqual(CoachMoveTarget.resolve(moving: mover, toISO: iso(4), todayISO: todayISO, rows: rows), .occupied(occupant))
        XCTAssertEqual(CoachMoveTarget.resolve(moving: mover, toISO: iso(5), todayISO: todayISO, rows: rows), .rest(rest))
        XCTAssertEqual(CoachMoveTarget.resolve(moving: mover, toISO: iso(6), todayISO: todayISO, rows: rows), .blocked,
                       "a completed occupant is not offered")
        XCTAssertEqual(CoachMoveTarget.resolve(moving: mover, toISO: iso(7), todayISO: todayISO, rows: rows), .blocked)
        XCTAssertEqual(CoachMoveTarget.resolve(moving: mover, toISO: iso(-1), todayISO: todayISO, rows: rows), .blocked,
                       "a past day is not offered")
    }

    func testB6Copy() {
        XCTAssertEqual(CoachWorkoutCopy.occupied(weekday: "Wednesday", type: "Easy", metric: "5 km"),
                       "\u{2068}Wednesday\u{2069} already has \u{2068}Easy\u{2069} \u{2068}5 km\u{2069}")
        XCTAssertEqual(CoachWorkoutCopy.occupied(weekday: "Wednesday", type: "Rest", metric: nil),
                       "\u{2068}Wednesday\u{2069} already has \u{2068}Rest\u{2069}")
        XCTAssertEqual(CoachWorkoutCopy.replaceYour(type: "tempo"), "Replace your \u{2068}tempo\u{2069}")
        XCTAssertFalse(CoachWorkoutMovePolicy.offersSwap, "founder decision 2026-12-03: Replace only")
    }

    // MARK: AC3: delete copy

    func testDeleteConfirmAddsTheGroupLineOnlyOnAGroupPlan() {
        let solo = context(isGroupPlan: false)
        let group = context(isGroupPlan: true)
        XCTAssertEqual(solo.deleteMessage(), "\u{2068}Yoni\u{2069} will see a rest day.")
        XCTAssertEqual(group.deleteMessage(),
                       "\u{2068}Yoni\u{2069} will see a rest day. Only \u{2068}Yoni\u{2069}'s plan changes.")
        XCTAssertEqual(CoachWorkoutCopy.deleteTitle(weekday: "Tuesday", type: "intervals", athlete: "Yoni"),
                       "Delete \u{2068}Tuesday\u{2069}'s \u{2068}intervals\u{2069} for \u{2068}Yoni\u{2069}?")
    }

    func testContextOffersChangesOnlyForTodayOnEditableRows() {
        let ctx = context(isGroupPlan: false)
        XCTAssertTrue(ctx.canChange(row(0)))
        XCTAssertTrue(ctx.canChange(row(5)))
        XCTAssertFalse(ctx.canChange(row(-1)), "past day")
        XCTAssertFalse(ctx.canChange(row(1, completed: true)), "completed")
        XCTAssertFalse(ctx.canChange(row(1, revision: nil)), "v1 read: no revision")
    }

    // MARK: Held changes as the coach sees them

    func testAppliedChangesRedrawTheRows() {
        let a = row(1, type: "tempo", distance: 8, revision: 0)
        let b = row(3, type: "easy", distance: 5, source: "coach", revision: 2)
        let rows = [a, b]

        let moved = CoachWorkoutChange.move(a, toISO: iso(2)).applied(to: rows)
        XCTAssertEqual(moved[0].scheduledDate, iso(2))
        XCTAssertTrue(moved[0].isCoachSet)

        let deleted = CoachWorkoutChange.delete(a).applied(to: rows)
        XCTAssertEqual(deleted[0].type, "rest")
        XCTAssertFalse(WorkoutAdherence.counts(deleted[0]))

        let replaced = CoachWorkoutChange.replace(mover: a, occupant: b).applied(to: rows)
        XCTAssertEqual(replaced[1].type, "tempo")
        XCTAssertEqual(replaced[1].plannedDistance, 8)
        XCTAssertEqual(replaced[1].scheduledDate, iso(3))
        XCTAssertEqual(replaced[0].type, "rest")

        let swapped = CoachWorkoutChange.swap(a, b).applied(to: rows)
        XCTAssertEqual(swapped[0].type, "easy")
        XCTAssertEqual(swapped[1].type, "tempo")
        XCTAssertEqual(swapped[0].scheduledDate, iso(1))
    }

    // MARK: Sending

    func testMoveAndDeleteSendTheRevision() async {
        let service = MockCoachWorkoutService()
        let a = row(1, revision: 3)
        let moved = await CoachWorkoutChangeSender.send(.move(a, toISO: iso(2)), using: service)
        XCTAssertEqual(moved, .saved)
        XCTAssertEqual(service.moves, [CoachMoveWorkoutParams(p_id: a.id, p_new_date: iso(2), p_revision: 3)])
        let deleted = await CoachWorkoutChangeSender.send(.delete(a), using: service)
        XCTAssertEqual(deleted, .saved)
        XCTAssertEqual(service.deletes, [CoachDeleteWorkoutParams(p_id: a.id, p_revision: 3)])
    }

    func testReplaceCopiesOntoTheOccupantThenClearsTheMover() async {
        let service = MockCoachWorkoutService()
        let mover = row(1, type: "tempo", distance: 8, revision: 3)
        let occupant = row(4, type: "easy", revision: 7)
        let outcome = await CoachWorkoutChangeSender.send(.replace(mover: mover, occupant: occupant), using: service)
        XCTAssertEqual(outcome, .saved)
        XCTAssertEqual(service.updates.first?.p_id, occupant.id)
        XCTAssertEqual(service.updates.first?.p_revision, 7)
        XCTAssertEqual(service.updates.first?.p_type, "tempo")
        XCTAssertEqual(service.deletes, [CoachDeleteWorkoutParams(p_id: mover.id, p_revision: 3)])
    }

    func testReplaceReportsHalfDoneWhenTheSecondCallFails() async {
        let service = MockCoachWorkoutService()
        service.writeFailures = [nil, PostgrestError(code: "40001", message: "edit_conflict")]
        let outcome = await CoachWorkoutChangeSender.send(.replace(mover: row(1), occupant: row(4)), using: service)
        XCTAssertEqual(outcome, .partlySaved)
    }

    func testAFailedFirstCallChangesNothing() async {
        let service = MockCoachWorkoutService()
        service.writeFailures = [PostgrestError(code: "P0001", message: "workout_not_editable")]
        let outcome = await CoachWorkoutChangeSender.send(.swap(row(1), row(4)), using: service)
        XCTAssertEqual(outcome, .failed(.alreadyRan))
        XCTAssertTrue(service.updates.isEmpty)
    }

    // MARK: AC4: the 5 s hold

    func testUndoInsideTheWindowSendsNothing() async throws {
        let service = MockCoachWorkoutService()
        let queue = CoachWorkoutChangeQueue(service: service, window: .milliseconds(150))
        let a = row(1, revision: 0)
        let id = queue.hold(.delete(a), toast: CoachWorkoutCopy.deletedToast)
        XCTAssertTrue(queue.isHeld(a.id))
        XCTAssertEqual(queue.held(for: athleteID).count, 1)
        queue.undo(id)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(service.calls, 0)
        XCTAssertTrue(queue.held.isEmpty)
        XCTAssertEqual(queue.consume(athleteID), .undone)
    }

    func testTheChangeIsSentWhenTheWindowEnds() async throws {
        let service = MockCoachWorkoutService()
        let queue = CoachWorkoutChangeQueue(service: service, window: .milliseconds(100))
        let a = row(1, revision: 2)
        queue.hold(.move(a, toISO: iso(3)), toast: CoachWorkoutCopy.movedTo(weekday: "Sunday"))
        XCTAssertEqual(service.calls, 0, "nothing goes out before the window ends")
        for _ in 0..<40 where !queue.held.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(service.moves.count, 1)
        XCTAssertEqual(queue.consume(athleteID), .saved)
        XCTAssertEqual(CoachWorkoutCopy.toastWithUndo("Deleted"), "Deleted · Undo")
    }

    func testUndoAfterTheWindowCannotStopASendInFlight() async {
        let service = MockCoachWorkoutService()
        let queue = CoachWorkoutChangeQueue(service: service, window: .seconds(60))
        let a = row(1, revision: 0)
        let id = queue.hold(.delete(a), toast: CoachWorkoutCopy.deletedToast)
        let send = Task { await queue.fire(id) }
        await Task.yield()
        queue.undo(id)
        await send.value
        XCTAssertEqual(service.deletes.count, 1)
        XCTAssertEqual(queue.consume(athleteID), .saved, "the result is the real one, not 'undone'")
    }

    func testAHeldMoveMakesItsDayTakenForTheNextMove() {
        let a = row(1, revision: 0)
        let b = row(2, revision: 0)
        let rows = CoachWorkoutChange.move(a, toISO: iso(5)).applied(to: [a, b])
        XCTAssertNotEqual(CoachMoveTarget.resolve(moving: b, toISO: iso(5), todayISO: iso(0), rows: rows), .free)
    }

    func testDefaultWindowIsFiveSeconds() {
        XCTAssertEqual(CoachWorkoutMovePolicy.undoWindow, .seconds(5))
    }

    // MARK: AC7 and AC3: athlete side

    func testAthleteTagText() {
        XCTAssertEqual(CoachLockTag.text(coachName: "Dana", fromCoach: false, edited: true, rest: false),
                       "Edited by \u{2068}Dana\u{2069}")
        XCTAssertEqual(CoachLockTag.text(coachName: "Dana", fromCoach: false, edited: false, rest: true),
                       "Rest (from \u{2068}Dana\u{2069})")
        XCTAssertEqual(CoachLockTag.text(coachName: "Dana", fromCoach: true, edited: false, rest: false),
                       "From \u{2068}Dana\u{2069}")
    }

    func testUpdatedPillLastsFortyEightHoursOnUnrunCoachRows() {
        var workout = WorkoutSummary(id: UUID(), scheduledDate: today, planID: UUID(), weekday: "THU", date: "3",
                                     kind: .easy, title: "Easy", distance: "5 km", detail: "", isToday: true,
                                     isComplete: false)
        workout.coachLocked = true
        workout.coachUpdatedAt = today.addingTimeInterval(-47 * 3600)
        XCTAssertTrue(workout.showsCoachUpdatedPill(now: today))
        workout.coachUpdatedAt = today.addingTimeInterval(-49 * 3600)
        XCTAssertFalse(workout.showsCoachUpdatedPill(now: today))
        workout.coachUpdatedAt = today.addingTimeInterval(-3600)
        workout.isComplete = true
        XCTAssertFalse(workout.showsCoachUpdatedPill(now: today))
    }

    func testAthleteRowDecodesCoachRestAndUpdatedAt() throws {
        let payload = """
        {"id":"\(UUID().uuidString)","plan_id":"\(UUID().uuidString)","week":1,"day":"Thu","type":"rest","distance":0,
         "completed":false,"scheduled_date":"2026-12-03","locked":true,"source":"coach","coach_edited":false,
         "updated_at":"2026-12-03T08:00:00.123+00:00"}
        """
        let row = try JSONDecoder().decode(DBWorkout.self, from: Data(payload.utf8))
        XCTAssertTrue(row.isCoachRest)
        let summary = row.toWorkoutSummary()
        XCTAssertTrue(summary.coachRest)
        XCTAssertFalse(summary.coachCreated, "a cleared day reads 'Rest (from …)', not 'From …'")
        XCTAssertNotNil(summary.coachUpdatedAt)
    }

    // MARK: Helpers

    private func editor(_ workout: CoachWorkoutSummary, service: MockCoachWorkoutService = MockCoachWorkoutService(),
                        reload: @escaping @MainActor () async throws -> CoachWorkoutSummary? = { nil }) -> CoachWorkoutEditorModel {
        CoachWorkoutEditorModel(athleteID: athleteID, athleteName: "Yoni",
                                edit: CoachWorkoutEditTarget(workout: workout, reload: reload),
                                today: today, calendar: calendar, service: service,
                                coachID: { [coachID] in coachID }, tracker: NoopTracker())
    }

    private func context(isGroupPlan: Bool) -> CoachWorkoutActionsContext {
        CoachWorkoutActionsContext(athleteName: "Yoni", calendar: calendar, today: today, isGroupPlan: isGroupPlan,
                                   upcoming: [], isHeld: { _ in false }, hold: { _, _ in },
                                   reload: { _ in nil }, onEdited: { _ in })
    }
}

private nonisolated final class NoopTracker: AnalyticsTracking, @unchecked Sendable {
    func track(_ event: String, properties: [String: Any]) {}
    func identify(userId: String, traits: [String: Any]) {}
    func register(properties: [String: Any]) {}
    func unregister(_ key: String) {}
    func reset() {}
}

private nonisolated final class V2Client: CoachReadFetching, @unchecked Sendable {
    let v2Failure: Error?
    var v1Calls = 0
    var v2Calls = 0

    init(v2Failure: Error?) { self.v2Failure = v2Failure }

    func listAthletes() async throws -> [CoachAthleteSummary] { [] }
    func plans(for athleteID: UUID) async throws -> [CoachPlanSummary] { [] }
    func runs(_ query: CoachRunQuery) async throws -> [CoachRunSummary] { [] }

    func workouts(_ query: CoachWorkoutQuery) async throws -> [CoachWorkoutSummary] {
        v1Calls += 1
        return []
    }

    func workoutsV2(_ query: CoachWorkoutQuery) async throws -> [CoachWorkoutSummary] {
        v2Calls += 1
        if let v2Failure { throw v2Failure }
        return []
    }
}
