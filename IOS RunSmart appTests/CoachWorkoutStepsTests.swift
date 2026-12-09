import XCTest
@testable import IOS_RunSmart_app

/// C8.3: structured steps and repeats (v1.3 C8.3 ACs 1-6, UX spec §B.5).
@MainActor
final class CoachWorkoutStepsTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private var today: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 10))! }

    private func pacedIntervals() -> CoachWorkoutSteps {
        CoachWorkoutSteps(items: [
            .step(CoachStep(kind: .warmup, amount: .time(seconds: 900))),
            .repeated(CoachRepeat(count: 6, steps: [
                CoachStep(kind: .run, amount: .distance(meters: 800), paceFrom: 230, paceTo: 240),
                CoachStep(kind: .recover, amount: .time(seconds: 90), recoverKind: .jog),
            ])),
            .step(CoachStep(kind: .cooldown, amount: .time(seconds: 600))),
        ])
    }

    private func editor(stepsEnabled: Bool) -> CoachWorkoutEditorModel {
        CoachWorkoutEditorModel(athleteID: UUID(), athleteName: "Yoni", date: today, today: today, calendar: calendar,
                                service: MockCoachWorkoutService(), coachID: { UUID() }, stepsEnabled: stepsEnabled)
    }

    // MARK: AC1 starter, step kinds, validation

    func testIntervalsOpensTheStarterStructure() {
        let model = editor(stepsEnabled: true)
        model.draft.kind = .intervals
        model.kindChanged()
        XCTAssertTrue(model.showsSteps)
        guard case .repeated(let block)? = model.draft.steps?.items[1] else { return XCTFail("starter has a repeat") }
        XCTAssertEqual(block.count, 6)
        XCTAssertEqual(block.steps.map(\.kind), [.run, .recover])
        XCTAssertEqual(block.steps[0].amount, .distance(meters: 800))
        XCTAssertTrue(model.canSave)
    }

    func testFlagOffShowsNoStepBuilder() {
        let model = editor(stepsEnabled: false)
        model.draft.kind = .intervals
        model.kindChanged()
        XCTAssertNil(model.draft.steps)
        XCTAssertFalse(model.showsSteps)
        model.draft.kind = .tempo
        XCTAssertFalse(model.offersSteps)
        XCTAssertNil(model.draft.params(athleteID: UUID(), workoutID: UUID(), calendar: calendar).p_workout_structure)
    }

    func testTempoAndLongOfferAddSteps() {
        let model = editor(stepsEnabled: true)
        model.draft.kind = .tempo
        XCTAssertTrue(model.offersSteps)
        model.addSteps()
        XCTAssertEqual(model.draft.steps?.summary, CoachWorkoutSteps.starter(.tempo).summary)
        model.removeSteps()
        XCTAssertNil(model.draft.steps)
    }

    func testValidationStrings() {
        XCTAssertEqual(CoachWorkoutSteps(items: []).errors.first, "Add at least one Run step")
        XCTAssertEqual(CoachWorkoutSteps(items: [.step(CoachStep(kind: .warmup, amount: .time(seconds: 600)))]).errors,
                       ["Add at least one Run step"])
        let empty = CoachWorkoutSteps(items: [
            .step(CoachStep(kind: .run, amount: .distance(meters: 1_000))),
            .repeated(CoachRepeat(count: 4, steps: [])),
        ])
        XCTAssertEqual(empty.errors, ["A repeat needs at least one step"])
        let once = CoachWorkoutSteps(items: [.repeated(CoachRepeat(count: 1, steps: [CoachStep(kind: .run, amount: .time(seconds: 60))]))])
        XCTAssertEqual(once.errors, ["Repeats must be between 2 and 30"])
        let thirtyOne = CoachWorkoutSteps(items: [.repeated(CoachRepeat(count: 31, steps: [CoachStep(kind: .run, amount: .time(seconds: 60))]))])
        XCTAssertEqual(thirtyOne.errors, ["Repeats must be between 2 and 30"])
        XCTAssertTrue(CoachWorkoutSteps.starter(.runWalk).errors.isEmpty)
    }

    func testOverFourHoursIsASoftWarning() {
        let long = CoachWorkoutSteps(items: [.step(CoachStep(kind: .run, amount: .time(seconds: 4 * 3_600 + 60)))])
        XCTAssertEqual(long.warning(), "This workout is over 4 hours. Check the steps.")
        XCTAssertTrue(long.errors.isEmpty, "Save is still allowed")
    }

    func testStepErrorBlocksSave() {
        let model = editor(stepsEnabled: true)
        model.draft.kind = .intervals
        model.kindChanged()
        model.updateSteps { $0.setRepeatCount(item: 1, count: 1) }
        XCTAssertEqual(model.errors[.steps], "Repeats must be between 2 and 30")
        XCTAssertFalse(model.canSave)
    }

    // MARK: AC2 preview and "{Athlete} sees:"

    func testPreviewWithPacesEverywhere() {
        let steps = CoachWorkoutSteps(items: [
            .step(CoachStep(kind: .run, amount: .distance(meters: 5_000), paceFrom: 295, paceTo: 305)),
            .step(CoachStep(kind: .run, amount: .time(seconds: 600), paceFrom: 300, paceTo: 300)),
        ])
        XCTAssertEqual(steps.previewLine(athlete: "Yoni"), "About 7 km · 35 min")
    }

    func testPreviewUsesEasyPaceAndSaysSo() {
        let line = CoachWorkoutSteps.starter(.intervals).previewLine(athlete: "Yoni", easyPace: 360)
            .replacingOccurrences(of: "\u{2068}", with: "").replacingOccurrences(of: "\u{2069}", with: "")
        XCTAssertTrue(line.contains("(estimated with Yoni's easy pace)"), line)
        XCTAssertTrue(line.hasPrefix("About "), line)
    }

    func testPreviewWithoutAnyPace() {
        let steps = CoachWorkoutSteps(items: [.step(CoachStep(kind: .run, amount: .distance(meters: 8_500)))])
        XCTAssertEqual(steps.previewLine(athlete: "Yoni"), "About 8.5 km · time depends on pace")
    }

    func testAthleteSummaryMatchesTheSpecExample() {
        XCTAssertEqual(pacedIntervals().summary,
                       "Warm-up 15 min · 6 × 800 m at 3:50–4:00 /km, 90 s jog · Cool-down 10 min")
        let model = editor(stepsEnabled: true)
        model.draft.kind = .intervals
        model.draft.steps = pacedIntervals()
        XCTAssertEqual(model.draft.summary, "Intervals · " + pacedIntervals().summary)
        XCTAssertEqual(CoachStepsCopy.athleteSees("Yoni"), BidiText.fill("{Athlete} sees:", ["Athlete": "Yoni"]))
    }

    // MARK: AC3 save writes structure and summary

    func testSaveWritesStructureAndSummary() throws {
        var draft = CoachWorkoutDraft(date: today)
        draft.kind = .intervals
        draft.steps = pacedIntervals()
        draft.note = "Hold back on the first two."
        let params = draft.params(athleteID: UUID(), workoutID: UUID(), calendar: calendar)
        XCTAssertNotNil(params.p_workout_structure)
        XCTAssertTrue(params.p_notes.hasPrefix("Intervals · Warm-up 15 min"))
        XCTAssertTrue(params.p_notes.hasSuffix("\n\nHold back on the first two."))
        XCTAssertNil(params.p_pace)
        XCTAssertEqual(params.p_distance, 4.8, accuracy: 0.001, "set distance only: the time steps have no pace")
        XCTAssertEqual(params.p_duration, 53)

        // Sent as a JSON object, never a string.
        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(params)) as? [String: Any]
        XCTAssertTrue(body?["p_workout_structure"] is [String: Any])
    }

    func testQueuedWorkoutWithStepsReadsBack() throws {
        var draft = CoachWorkoutDraft(date: today)
        draft.kind = .intervals
        draft.steps = pacedIntervals()
        let id = UUID()
        let item = PendingCoachWorkout(id: id, coachID: UUID(), athleteID: UUID(),
                                       params: draft.params(athleteID: UUID(), workoutID: id, calendar: calendar),
                                       title: "Intervals", summary: draft.summary, createdAt: today)
        let decoded = try JSONDecoder().decode(PendingCoachWorkout.self, from: JSONEncoder().encode(item))
        let structure = try XCTUnwrap(decoded.params.p_workout_structure)
        XCTAssertEqual(CoachWorkoutSteps(wireJSON: structure)?.wireJSON, pacedIntervals().wireJSON)
    }

    func testEffortWordsAreAllowedAsTargets() {
        let steps = CoachWorkoutSteps(items: [.step(CoachStep(kind: .run, amount: .time(seconds: 1_200), effort: .steady))])
        XCTAssertTrue(steps.errors.isEmpty)
        XCTAssertEqual(steps.items.first.map { CoachWorkoutSteps.spoken($0) }, "Run 20 minutes, steady")
    }

    // MARK: AC4 athlete detail, live-run guide, legacy

    func testCoachIntervalsGiveTheSameGuideAsTheTextPlan() throws {
        let coach = CoachWorkoutSteps(items: [.repeated(CoachRepeat(count: 6, steps: [
            CoachStep(kind: .run, amount: .distance(meters: 800)),
            CoachStep(kind: .recover, amount: .time(seconds: 90), recoverKind: .jog),
        ]))])
        let textPlan = WorkoutSummary(id: UUID(), scheduledDate: today, weekday: "Thu", date: "3", kind: .intervals,
                                      title: "Intervals", distance: "6 x 800m", detail: "90 s recovery",
                                      isToday: true, isComplete: false)
        var coachRow = textPlan
        coachRow.distance = "5.6 km"
        coachRow.detail = coach.summary
        coachRow.workoutStructure = coach.wireJSON

        let textGuide = try XCTUnwrap(StructuredWorkoutFactory.makeGuideSteps(for: textPlan))
        let textRepeats = textGuide.filter { $0.kind == .work || $0.kind == .recovery }
        let coachGuide = try XCTUnwrap(StructuredWorkoutFactory.makeGuideSteps(for: coachRow))
        XCTAssertEqual(coachGuide, textRepeats)
        XCTAssertEqual(coachGuide.count, 11, "6 reps with 5 recoveries")
        XCTAssertEqual(coachGuide.first?.repTotal, 6)
    }

    func testAthleteDetailShowsTheSteps() throws {
        var row = WorkoutSummary(id: UUID(), scheduledDate: today, weekday: "Thu", date: "3", kind: .intervals,
                                 title: "Intervals", distance: "", detail: "", isToday: true, isComplete: false)
        row.workoutStructure = pacedIntervals().wireJSON
        let rows = try XCTUnwrap(StructuredWorkoutFactory.makeSteps(for: row))
        XCTAssertEqual(rows.map(\.title), ["Warm-up", "Repeat 6×", "Cool-down"])
        XCTAssertEqual(rows[1].duration, "Run 800 m, Recover 90 s")
        XCTAssertEqual(rows[1].target, "3:50–4:00 /km")
    }

    func testOldClientsStillReadARepeat() throws {
        let object = try JSONSerialization.jsonObject(with: Data(pacedIntervals().wireJSON.utf8)) as? [String: Any]
        let steps = try XCTUnwrap(object?["steps"] as? [[String: Any]])
        XCTAssertEqual(steps[1]["reps_count"] as? Int, 6)
        XCTAssertEqual(steps[1]["rep_distance"] as? String, "800 m")
        XCTAssertEqual(steps[1]["note"] as? String, "90 s jog recovery")
        XCTAssertEqual(StructuredWorkoutFactory.parseRecovery(from: "90 s jog recovery"), .duration(seconds: 90))
    }

    func testUnknownLegacyStructureIsReadOnlyWithRebuild() {
        let legacy = #"{"steps":[{"type":"warmup","duration_seconds":600},{"type":"repeat","reps_count":6,"rep_distance":"400 m","note":"90 s recovery"}]}"#
        XCTAssertNil(CoachWorkoutSteps(wireJSON: legacy))
        let row = CoachWorkoutSummary(id: UUID(), athleteID: UUID(), planID: UUID(), scheduledDate: "2026-12-05",
                                      type: "intervals", plannedDistance: 6, notes: "6 x 400m with 90 s recovery",
                                      source: "ai", coachRevision: 1, workoutStructure: legacy)
        let model = CoachWorkoutEditorModel(athleteID: UUID(), athleteName: "Yoni",
                                            edit: CoachWorkoutEditTarget(workout: row, reload: { nil }),
                                            today: today, calendar: calendar, service: MockCoachWorkoutService(),
                                            coachID: { UUID() }, stepsEnabled: true)
        XCTAssertTrue(model.showsUnreadableSteps)
        XCTAssertFalse(model.showsSteps)
        // Saving without rebuilding keeps the AI steps untouched.
        let params = model.draft.updateParams(workoutID: row.id, revision: 1, calendar: calendar)
        XCTAssertEqual(params.p_workout_structure, legacy)
        model.addSteps()
        XCTAssertTrue(model.showsSteps)
        XCTAssertNotEqual(model.draft.updateParams(workoutID: row.id, revision: 1, calendar: calendar).p_workout_structure, legacy)
    }

    func testEditingACoachWorkoutLoadsItsSteps() {
        var draft = CoachWorkoutDraft(date: today)
        draft.kind = .intervals
        draft.steps = pacedIntervals()
        draft.note = "Easy on the last rep."
        let row = CoachWorkoutSummary(id: UUID(), athleteID: UUID(), planID: UUID(), scheduledDate: "2026-12-05",
                                      type: "intervals", plannedDistance: 6, notes: draft.notesText, source: "coach",
                                      coachRevision: 2, workoutStructure: pacedIntervals().wireJSON)
        let loaded = CoachWorkoutDraft(workout: row, calendar: calendar)
        XCTAssertEqual(loaded.steps?.wireJSON, pacedIntervals().wireJSON)
        XCTAssertEqual(loaded.note, "Easy on the last rep.")
    }

    // MARK: AC5 VoiceOver

    func testStepsReadAsSentences() {
        let repeatItem = pacedIntervals().items[1]
        XCTAssertEqual(CoachWorkoutSteps.spoken(repeatItem),
                       "Repeat 6 times: run 800 meters at 3 minutes 50 seconds per kilometer to 4 minutes per kilometer, then recover 90 seconds jogging")
    }

    func testMoveUpAndDown() {
        var steps = pacedIntervals()
        let warmup = CoachStepPath(item: 0, inner: nil)
        XCTAssertFalse(steps.canMove(warmup, by: -1))
        steps.move(warmup, by: 1)
        guard case .repeated = steps.items[0] else { return XCTFail("repeat moved up") }
        let recover = CoachStepPath(item: 0, inner: 1)
        steps.move(recover, by: -1)
        guard case .repeated(let block) = steps.items[0] else { return XCTFail() }
        XCTAssertEqual(block.steps.map(\.kind), [.recover, .run])
    }

    func testDeleteAndUndo() {
        let model = editor(stepsEnabled: true)
        model.draft.kind = .intervals
        model.draft.steps = pacedIntervals()
        model.deleteStep(at: CoachStepPath(item: 2, inner: nil))
        XCTAssertEqual(model.draft.steps?.items.count, 2)
        XCTAssertNotNil(model.undoSteps)
        model.undoDelete()
        XCTAssertEqual(model.draft.steps?.wireJSON, pacedIntervals().wireJSON)
        XCTAssertNil(model.undoSteps)
    }

    // MARK: AC6 round trips

    func testCodableRoundTrip() throws {
        let steps = pacedIntervals()
        let decoded = try JSONDecoder().decode(CoachWorkoutSteps.self, from: JSONEncoder().encode(steps))
        XCTAssertEqual(decoded, steps)
        var draft = CoachWorkoutDraft(date: today)
        draft.steps = steps
        XCTAssertEqual(try JSONDecoder().decode(CoachWorkoutDraft.self, from: JSONEncoder().encode(draft)), draft)
    }

    func testWireRoundTrip() throws {
        for steps in [pacedIntervals(), .starter(.intervals), .starter(.tempo), .starter(.runWalk)] {
            let parsed = try XCTUnwrap(CoachWorkoutSteps(wireJSON: steps.wireJSON))
            XCTAssertEqual(parsed.wireJSON, steps.wireJSON)
            XCTAssertEqual(parsed.summary, steps.summary)
        }
    }

    func testWireShapePassesTheServerCheck() throws {
        // coach_workout_structure_ok: an object under 16 KB whose "steps" is 1-100 objects.
        let json = pacedIntervals().wireJSON
        XCTAssertLessThan(json.utf8.count, 16_384)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let steps = try XCTUnwrap(object["steps"] as? [Any])
        XCTAssertTrue((1...100).contains(steps.count))
        XCTAssertTrue(steps.allSatisfy { $0 is [String: Any] })
    }

    func testMalformedWireIsNotSteps() {
        for bad in ["", "[]", #"{"version":1}"#, #"{"version":1,"steps":[]}"#,
                    #"{"version":1,"steps":[{"type":"run"}]}"#, #"{"version":1,"steps":[{"type":"swim","duration_seconds":60}]}"#] {
            XCTAssertNil(CoachWorkoutSteps(wireJSON: bad), bad)
        }
    }

    func testOutOfRangeRepeatIsNotSteps() {
        let huge = #"{"version":1,"steps":[{"type":"repeat","repeat_count":100000000,"steps":[{"type":"run","duration_seconds":60}]}]}"#
        XCTAssertNil(CoachWorkoutSteps(wireJSON: huge))
    }

    func testFlagOffEditSavesThePlainFields() {
        let row = CoachWorkoutSummary(id: UUID(), athleteID: UUID(), planID: UUID(), scheduledDate: "2026-12-05",
                                      type: "intervals", plannedDistance: 6, notes: "Intervals", source: "coach",
                                      coachRevision: 1, workoutStructure: pacedIntervals().wireJSON)
        let model = CoachWorkoutEditorModel(athleteID: UUID(), athleteName: "Yoni",
                                            edit: CoachWorkoutEditTarget(workout: row, reload: { nil }),
                                            today: today, calendar: calendar, service: MockCoachWorkoutService(),
                                            coachID: { UUID() }, stepsEnabled: false)
        XCTAssertNil(model.draft.steps)
        XCTAssertFalse(model.hasChanges)
        XCTAssertEqual(model.draft.updateParams(workoutID: row.id, revision: 1, calendar: calendar).p_workout_structure,
                       pacedIntervals().wireJSON, "untouched: the row keeps its steps")
        model.draft.distanceText = "8"
        let params = model.draft.updateParams(workoutID: row.id, revision: 1, calendar: calendar)
        XCTAssertEqual(params.p_distance, 8)
        XCTAssertNil(params.p_workout_structure, "an edited target no longer matches the old steps")
    }

    func testRemovingLoadedStepsSendsNoStructure() {
        let row = CoachWorkoutSummary(id: UUID(), athleteID: UUID(), planID: UUID(), scheduledDate: "2026-12-05",
                                      type: "tempo", plannedDistance: 8, notes: "Tempo", source: "coach",
                                      coachRevision: 1, workoutStructure: CoachWorkoutSteps.starter(.tempo).wireJSON)
        let model = CoachWorkoutEditorModel(athleteID: UUID(), athleteName: "Yoni",
                                            edit: CoachWorkoutEditTarget(workout: row, reload: { nil }),
                                            today: today, calendar: calendar, service: MockCoachWorkoutService(),
                                            coachID: { UUID() }, stepsEnabled: true)
        XCTAssertTrue(model.showsSteps)
        model.removeSteps()
        XCTAssertTrue(model.hasChanges)
        XCTAssertFalse(model.showsUnreadableSteps)
        XCTAssertNil(model.draft.updateParams(workoutID: row.id, revision: 1, calendar: calendar).p_workout_structure,
                     "removed steps must not come back from the loaded row")
    }

    func testSummaryOverTheServerNotesLimitBlocksSave() {
        let model = editor(stepsEnabled: true)
        model.draft.kind = .intervals
        model.draft.steps = CoachWorkoutSteps(items: (0..<80).map { _ in
            .step(CoachStep(kind: .run, amount: .time(seconds: 60), paceFrom: 300, paceTo: 315))
        })
        XCTAssertGreaterThan(model.draft.notesText.unicodeScalars.count, CoachWorkoutDraft.notesLimit)
        XCTAssertEqual(model.errors[.steps], CoachStepsCopy.summaryTooLong)
        XCTAssertFalse(model.canSave)
    }

    func testOldOutboxEntryWithoutStepsStillDecodes() throws {
        var draft = CoachWorkoutDraft(date: today)
        draft.kind = .easy
        let data = try JSONEncoder().encode(draft)
        var object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "steps")
        let decoded = try JSONDecoder().decode(CoachWorkoutDraft.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(decoded.steps)
    }
}
