import Supabase
import XCTest
@testable import IOS_RunSmart_app

/// C8.2: coach creates a simple workout. Covers the §B.4 fields and exact validation strings (AC2),
/// Rest hiding targets, the RPC parameters and text summary for old clients (AC4), the outbox:
/// offline queue with the same id (AC3), link ended (AC6), refusals, the v2 copy (AC7), the
/// "From {Coach}" row flag, and the coach_workout_saved event (no names, dates or notes).
@MainActor
final class CoachWorkoutServiceTests: XCTestCase {
    private nonisolated final class SpyAnalytics: AnalyticsTracking, @unchecked Sendable {
        var events: [(name: String, properties: [String: Any])] = []
        func track(_ event: String, properties: [String: Any]) { events.append((event, properties)) }
        func identify(userId: String, traits: [String: Any]) {}
        func register(properties: [String: Any]) {}
        func unregister(_ key: String) {}
        func reset() {}
    }

    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Jerusalem")!
        return calendar
    }()

    private var today: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 10))! }
    private func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: today))! }

    private let athleteID = UUID()
    private let coachID = UUID()
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "CoachWorkoutServiceTests.\(UUID().uuidString)")
    }

    private func outbox() -> CoachWorkoutOutbox {
        let coach = coachID
        return CoachWorkoutOutbox(defaults: defaults, sessionCoachID: { coach }, now: { [today] in today })
    }

    private func item(_ draft: CoachWorkoutDraft, id: UUID = UUID()) -> PendingCoachWorkout {
        PendingCoachWorkout(id: id, coachID: coachID, athleteID: athleteID,
                            params: draft.params(athleteID: athleteID, workoutID: id, calendar: calendar),
                            title: draft.kind.title, summary: draft.summary, createdAt: today)
    }

    // MARK: AC2: fields, defaults, validation strings

    func testDefaultsAreEasyFiveKilometersAnyPace() {
        let draft = CoachWorkoutDraft(date: day(1))
        XCTAssertEqual(draft.kind, .easy)
        XCTAssertEqual(draft.target, .distance)
        XCTAssertFalse(draft.usesPace)
        XCTAssertTrue(draft.errors(today: today, calendar: calendar).isEmpty)
    }

    func testValidationStringsMatchSpec() {
        var draft = CoachWorkoutDraft(date: day(-1))
        draft.distanceText = "0.4"
        draft.usesPace = true
        draft.paceFrom = 330
        draft.paceTo = 300
        draft.note = String(repeating: "a", count: 501)
        let errors = draft.errors(today: today, calendar: calendar)
        XCTAssertEqual(errors[.date], "Pick today or a later day")
        XCTAssertEqual(errors[.target], "Enter a distance between 0.5 and 50 km")
        XCTAssertEqual(errors[.pace], "The faster pace should come first")
        XCTAssertEqual(errors[.note], "Keep notes under 500 characters")

        draft.target = .time
        draft.minutesText = "4"
        XCTAssertEqual(draft.errors(today: today, calendar: calendar)[.target], "Enter a time between 5 minutes and 5 hours")
        draft.minutesText = "301"
        XCTAssertEqual(draft.errors(today: today, calendar: calendar)[.target], "Enter a time between 5 minutes and 5 hours")
        draft.minutesText = "300"
        XCTAssertNil(draft.errors(today: today, calendar: calendar)[.target])
    }

    func testDistanceBoundsAndCommaDecimal() {
        var draft = CoachWorkoutDraft(date: day(0))
        for (text, valid) in [("0.5", true), ("50", true), ("50.1", false), ("", false), ("abc", false), ("7,5", true)] {
            draft.distanceText = text
            XCTAssertEqual(draft.errors(today: today, calendar: calendar)[.target] == nil, valid, text)
        }
        XCTAssertEqual(draft.distanceKm, 7.5)
    }

    func testRestHidesTargetAndPaceButKeepsNote() {
        var draft = CoachWorkoutDraft(date: day(2))
        draft.kind = .rest
        draft.distanceText = ""
        draft.usesPace = true
        draft.paceFrom = 400
        draft.paceTo = 300
        draft.note = "Sleep in"
        XCTAssertFalse(draft.showsTarget)
        XCTAssertTrue(draft.errors(today: today, calendar: calendar).isEmpty)
        let params = draft.params(athleteID: athleteID, workoutID: UUID(), calendar: calendar)
        XCTAssertEqual(params.p_type, "rest")
        XCTAssertEqual(params.p_distance, 0)
        XCTAssertNil(params.p_duration)
        XCTAssertNil(params.p_pace)
        XCTAssertEqual(params.p_notes, "Rest day\n\nSleep in")
    }

    func testNoteCounterAppearsAt450() {
        let model = CoachWorkoutEditorModel(athleteID: athleteID, athleteName: "Yoni", date: day(1), today: today,
                                            calendar: calendar, service: MockCoachWorkoutService(), outbox: outbox(),
                                            coachID: { [coachID] in coachID })
        model.draft.note = String(repeating: "a", count: 449)
        XCTAssertFalse(model.showsNoteCounter)
        model.draft.note = String(repeating: "a", count: 450)
        XCTAssertTrue(model.showsNoteCounter)
    }

    // MARK: AC4: parameters and text summary

    func testDistanceParamsAndSummaryWithPaceRange() {
        var draft = CoachWorkoutDraft(date: day(5))
        draft.kind = .tempo
        draft.distanceText = "8.25"
        draft.usesPace = true
        draft.paceFrom = 270
        draft.paceTo = 285
        draft.note = "  Stay relaxed  "
        let id = UUID()
        let params = draft.params(athleteID: athleteID, workoutID: id, calendar: calendar)
        XCTAssertEqual(params.p_id, id)
        XCTAssertEqual(params.p_athlete, athleteID)
        XCTAssertEqual(params.p_date, "2026-12-08")
        XCTAssertEqual(params.p_type, "tempo")
        XCTAssertEqual(params.p_distance, 8.25)
        XCTAssertNil(params.p_duration)
        XCTAssertEqual(params.p_pace, 277, "one pace column: the middle of the range")
        XCTAssertEqual(params.p_notes, "Tempo run · 8.25 km · 4:30–4:45 /km\n\nStay relaxed")
    }

    func testTimeTargetSendsZeroDistanceAndMinutes() {
        var draft = CoachWorkoutDraft(date: day(1))
        draft.kind = .long
        draft.target = .time
        draft.minutesText = "90"
        let params = draft.params(athleteID: athleteID, workoutID: UUID(), calendar: calendar)
        XCTAssertEqual(params.p_distance, 0)
        XCTAssertEqual(params.p_duration, 90)
        XCTAssertNil(params.p_pace)
        XCTAssertEqual(params.p_notes, "Long run · 90 min")
    }

    func testRaceMapsToRacePaceType() {
        XCTAssertEqual(CoachWorkoutKind.race.dbType, "race-pace")
        XCTAssertEqual(Set(CoachWorkoutKind.menu.map(\.dbType)),
                       ["easy", "long", "tempo", "intervals", "hill", "recovery", "race-pace", "rest"])
        XCTAssertFalse(CoachWorkoutKind.ownMenu.contains(.rest))
        // C8.4: every type the server accepts maps back to a kind, so an edit keeps it.
        for type in ["easy", "tempo", "intervals", "long", "time-trial", "hill", "rest", "race-pace", "recovery", "fartlek"] {
            XCTAssertEqual(CoachWorkoutKind(dbType: type)?.dbType, type)
        }
    }

    func testParamsEncodeEveryKeyWithNulls() throws {
        let draft = CoachWorkoutDraft(date: day(1))
        let data = try JSONEncoder().encode(draft.params(athleteID: athleteID, workoutID: UUID(), calendar: calendar))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["p_athlete", "p_id", "p_date", "p_type", "p_distance", "p_duration",
                                        "p_pace", "p_notes", "p_workout_structure", "p_intensity"])
        XCTAssertTrue(json["p_workout_structure"] is NSNull)
        XCTAssertTrue(json["p_duration"] is NSNull)
    }

    // MARK: AC3 / AC6: outbox

    func testSaveReachesServer() async {
        let service = MockCoachWorkoutService()
        let box = outbox()
        let outcome = await box.send(item(CoachWorkoutDraft(date: day(1))), using: service)
        XCTAssertEqual(outcome, .saved)
        XCTAssertTrue(box.pending.isEmpty)
        XCTAssertEqual(service.created.count, 1)
    }

    func testOfflineSaveQueuesAndFlushKeepsSameID() async {
        let service = MockCoachWorkoutService(failure: URLError(.notConnectedToInternet))
        let box = outbox()
        let queued = item(CoachWorkoutDraft(date: day(1)))
        let outcome = await box.send(queued, using: service)
        XCTAssertEqual(outcome, .queued)
        XCTAssertEqual(box.pending(coachID: coachID, athleteID: athleteID).map(\.id), [queued.id])
        XCTAssertEqual(box.pendingDates(coachID: coachID, athleteID: athleteID), ["2026-12-04"])

        // Survives a relaunch.
        XCTAssertEqual(outbox().pending.map(\.id), [queued.id])

        // Still offline: kept.
        await box.flush(using: service, coachID: coachID)
        XCTAssertEqual(box.pending.count, 1)

        service.failure = nil
        let sent = await box.flush(using: service, coachID: coachID)
        XCTAssertEqual(sent, 1)
        XCTAssertTrue(box.pending.isEmpty)
        XCTAssertEqual(Array(service.created.keys), [queued.id], "the retry reuses the workout's own id")

        // A second send of the same id is the server's retry path, never a second row.
        _ = await box.send(queued, using: service)
        XCTAssertEqual(service.created.count, 1)
    }

    func testLinkEndedOnSyncStaysUntilDiscard() async {
        let service = MockCoachWorkoutService(failure: URLError(.timedOut))
        let box = outbox()
        let queued = item(CoachWorkoutDraft(date: day(1)))
        _ = await box.send(queued, using: service)
        service.failure = PostgrestError(code: "P0001", message: "link_inactive")
        await box.flush(using: service, coachID: coachID)
        XCTAssertEqual(box.pending.first?.status, .linkEnded)
        XCTAssertEqual(box.pending.first?.failure, .linkEnded)

        // Not sent again.
        let calls = service.calls
        await box.flush(using: service, coachID: coachID)
        XCTAssertEqual(service.calls, calls)

        box.discard(id: queued.id)
        XCTAssertTrue(box.pending.isEmpty)
    }

    func testKillSwitchKeepsItQueued() async {
        let service = MockCoachWorkoutService(failure: URLError(.timedOut))
        let box = outbox()
        _ = await box.send(item(CoachWorkoutDraft(date: day(1))), using: service)
        service.failure = PostgrestError(code: "P0001", message: "v2_unavailable")
        await box.flush(using: service, coachID: coachID)
        XCTAssertEqual(box.pending.first?.status, .waiting)
    }

    func testRefusedOnSyncShowsReason() async {
        let service = MockCoachWorkoutService(failure: URLError(.timedOut))
        let box = outbox()
        _ = await box.send(item(CoachWorkoutDraft(date: day(1))), using: service)
        service.failure = PostgrestError(code: "P0001", message: "date_taken")
        await box.flush(using: service, coachID: coachID)
        XCTAssertEqual(box.pending.first?.status, .failed)
        XCTAssertEqual(box.pending.first?.failure?.message(athlete: "Yoni"), "That day already has a workout.")
    }

    func testAnotherCoachSignedInSendsNothing() async {
        let service = MockCoachWorkoutService()
        let box = CoachWorkoutOutbox(defaults: defaults, sessionCoachID: { UUID() })
        let outcome = await box.send(item(CoachWorkoutDraft(date: day(1))), using: service)
        XCTAssertEqual(outcome, .skipped)
        XCTAssertEqual(service.calls, 0)
    }

    func testOldQueuedItemsExpire() async {
        let service = MockCoachWorkoutService(failure: URLError(.timedOut))
        let box = outbox()
        let old = PendingCoachWorkout(id: UUID(), coachID: coachID, athleteID: athleteID,
                                      params: CoachWorkoutDraft(date: day(1)).params(athleteID: athleteID, workoutID: UUID(), calendar: calendar),
                                      title: "Easy run", summary: "Easy run · 5 km",
                                      createdAt: today.addingTimeInterval(-15 * 24 * 3600))
        _ = await box.send(old, using: service)
        await box.flush(using: service, coachID: coachID)
        XCTAssertTrue(box.pending.isEmpty)
    }

    func testRefusalAfterAccountSwitchKeepsItForTheCoach() async {
        var signedIn: UUID? = coachID
        let box = CoachWorkoutOutbox(defaults: defaults, sessionCoachID: { signedIn }, now: { [today] in today })
        let service = MockCoachWorkoutService(failure: URLError(.timedOut))
        _ = await box.send(item(CoachWorkoutDraft(date: day(1))), using: service)
        // The request goes out, then another account signs in before the refusal comes back.
        service.failure = PostgrestError(code: "42501", message: "not_coach")
        service.onCreate = { signedIn = UUID() }
        await box.flush(using: service, coachID: coachID)
        XCTAssertEqual(box.pending.first?.status, .waiting, "not marked link-ended for the original coach")
    }

    func testRefusedRowsExpireToo() async {
        let box = outbox()
        let service = MockCoachWorkoutService(failure: URLError(.timedOut))
        let old = PendingCoachWorkout(id: UUID(), coachID: coachID, athleteID: athleteID,
                                      params: CoachWorkoutDraft(date: day(1)).params(athleteID: athleteID, workoutID: UUID(), calendar: calendar),
                                      title: "Easy run", summary: "Easy run · 5 km",
                                      createdAt: today.addingTimeInterval(-15 * 24 * 3600), status: .linkEnded)
        _ = await box.send(old, using: service)
        await box.flush(using: service, coachID: coachID)
        XCTAssertTrue(box.pending.isEmpty)
    }

    // MARK: Error map

    func testErrorMap() {
        func map(_ message: String, _ code: String = "P0001", detail: String? = nil) -> CoachWorkoutError {
            CoachWorkoutError.map(PostgrestError(detail: detail, code: code, message: message))
        }
        XCTAssertEqual(map("not_coach", "42501"), .linkEnded)
        XCTAssertEqual(map("link_inactive"), .linkEnded)
        XCTAssertEqual(map("v2_unavailable"), .needsLatestApp)
        XCTAssertEqual(map("date_taken"), .dateTaken)
        XCTAssertEqual(map("workout_not_editable"), .pastDay)
        XCTAssertEqual(map("invalid_workout", "22023", detail: "date"), .pastDay)
        XCTAssertEqual(map("invalid_workout", "22023", detail: "distance"), .rejected)
        XCTAssertEqual(map("no_active_plan", "P0002"), .noActivePlan)
        XCTAssertEqual(map("Could not find the function public.coach_create_workout", "PGRST202"), .unavailable)
        XCTAssertEqual(CoachWorkoutError.map(URLError(.notConnectedToInternet)), .notSent)
    }

    // MARK: Editor model

    func testEditorSavesOnceAndTracksEventWithoutPersonalData() async {
        let service = MockCoachWorkoutService()
        let spy = SpyAnalytics()
        let model = CoachWorkoutEditorModel(athleteID: athleteID, athleteName: "Yoni", date: day(1), today: today,
                                            calendar: calendar, service: service, outbox: outbox(),
                                            coachID: { [coachID] in coachID }, tracker: spy)
        model.draft.note = "Private note"
        let result = await model.save()
        XCTAssertEqual(result, .saved)
        XCTAssertEqual(spy.events.map(\.name), ["coach_workout_saved"])
        let props = spy.events[0].properties
        XCTAssertEqual(props["action"] as? String, "create")
        XCTAssertEqual(props["source_before"] as? String, "none")
        XCTAssertEqual(props["has_steps"] as? Bool, false)
        XCTAssertEqual(Set(props.keys), ["action", "source_before", "has_steps"])
    }

    func testEditorOfflineReturnsQueued() async {
        let model = CoachWorkoutEditorModel(athleteID: athleteID, athleteName: "Yoni", date: day(1), today: today,
                                            calendar: calendar, service: MockCoachWorkoutService(failure: URLError(.notConnectedToInternet)),
                                            outbox: outbox(), coachID: { [coachID] in coachID }, tracker: SpyAnalytics())
        let result = await model.save()
        XCTAssertEqual(result, .queued)
        XCTAssertEqual(CoachWorkoutCopy.savedOffline(athlete: "Yoni"),
                       BidiText.fill("Saved on this phone. It'll reach {Athlete} when you're online.", ["Athlete": "Yoni"]))
    }

    func testEditorLinkEndedShowsBannerAndKeepsNothing() async {
        let box = outbox()
        let model = CoachWorkoutEditorModel(athleteID: athleteID, athleteName: "Yoni", date: day(1), today: today,
                                            calendar: calendar,
                                            service: MockCoachWorkoutService(failure: PostgrestError(code: "42501", message: "not_coach")),
                                            outbox: box, coachID: { [coachID] in coachID }, tracker: SpyAnalytics())
        let result = await model.save()
        XCTAssertNil(result)
        XCTAssertTrue(model.linkEnded)
        XCTAssertFalse(model.canSave)
        XCTAssertTrue(box.pending.isEmpty)
    }

    func testEditorRefusalKeepsDraftAndShowsCopy() async {
        let model = CoachWorkoutEditorModel(athleteID: athleteID, athleteName: "Yoni", date: day(1), today: today,
                                            calendar: calendar,
                                            service: MockCoachWorkoutService(failure: PostgrestError(code: "P0001", message: "v2_unavailable")),
                                            outbox: outbox(), coachID: { [coachID] in coachID }, tracker: SpyAnalytics())
        model.draft.note = "Keep me"
        let result = await model.save()
        XCTAssertNil(result)
        XCTAssertEqual(model.serverMessage, CoachWorkoutCopy.needsLatestApp(athlete: "Yoni"))
        XCTAssertEqual(model.draft.note, "Keep me")
        model.edited()
        XCTAssertNil(model.serverMessage)
    }

    func testEditorBlocksTakenDayAndWarnsForToday() {
        let model = CoachWorkoutEditorModel(athleteID: athleteID, athleteName: "Yoni", date: day(0), today: today,
                                            calendar: calendar, takenDates: ["2026-12-04"],
                                            service: MockCoachWorkoutService(), outbox: outbox(),
                                            coachID: { [coachID] in coachID })
        XCTAssertTrue(model.isToday)
        XCTAssertTrue(model.canSave)
        model.draft.date = day(1)
        XCTAssertEqual(model.errors[.date], "That day already has a workout.")
        XCTAssertFalse(model.canSave)
        XCTAssertFalse(model.isToday)
        XCTAssertEqual(model.dateRange.upperBound, day(27))
    }

    func testEditorNeverOpensOnAPastDay() {
        let model = CoachWorkoutEditorModel(athleteID: athleteID, athleteName: "Yoni", date: day(-3), today: today,
                                            calendar: calendar, service: MockCoachWorkoutService(), outbox: outbox(),
                                            coachID: { [coachID] in coachID })
        XCTAssertEqual(model.draft.date, day(0))
        XCTAssertFalse(model.hasChanges)
    }

    // MARK: AC1 / AC7: where Add shows

    func testAddContextOffersOnlyEmptyDaysFromToday() {
        let context = CoachAddWorkoutContext(athleteID: athleteID, athleteName: "Yoni", calendar: calendar,
                                             takenDates: ["2026-12-03", "2026-12-04"], needsLatestApp: false,
                                             onFinish: { _ in })
        XCTAssertFalse(context.offersAdd(on: day(-1), isEmpty: true, today: today))
        XCTAssertFalse(context.offersAdd(on: day(2), isEmpty: false, today: today))
        XCTAssertFalse(context.offersAdd(on: day(1), isEmpty: true, today: today), "queued workout that day")
        XCTAssertTrue(context.offersAdd(on: day(2), isEmpty: true, today: today))
        XCTAssertEqual(context.firstFreeDay(from: today), day(2))
    }

    func testNeedsLatestAppCopyUsesBrandName() {
        XCTAssertEqual(CoachWorkoutCopy.needsLatestApp(athlete: "Yoni"),
                       BidiText.fill("{Athlete} needs the latest {App}", ["Athlete": "Yoni", "App": RunSmartBrand.appName]))
    }

    // MARK: Athlete side: "From {Coach}"

    func testCoachCreatedRowShowsFromCoach() throws {
        func row(_ extra: [String: Any]) throws -> DBWorkout {
            var payload: [String: Any] = [
                "id": UUID().uuidString, "plan_id": UUID().uuidString, "week": 1, "day": "Thu",
                "type": "easy", "distance": 5.0, "completed": false, "scheduled_date": "2026-12-04",
            ]
            payload.merge(extra) { $1 }
            return try JSONDecoder().decode(DBWorkout.self, from: JSONSerialization.data(withJSONObject: payload))
        }
        let created = try row(["source": "coach", "locked": true, "coach_edited": false]).toWorkoutSummary()
        XCTAssertTrue(created.coachLocked)
        XCTAssertTrue(created.coachCreated)

        let edited = try row(["source": "coach", "locked": true, "coach_edited": true]).toWorkoutSummary()
        XCTAssertTrue(edited.coachLocked)
        XCTAssertFalse(edited.coachCreated)

        let legacy = try row([:]).toWorkoutSummary()
        XCTAssertFalse(legacy.coachLocked)
        XCTAssertFalse(legacy.coachCreated)

        XCTAssertEqual(CoachWorkoutCopy.fromCoach("Dana"), BidiText.fill("From {Coach}", ["Coach": "Dana"]))
    }
}
