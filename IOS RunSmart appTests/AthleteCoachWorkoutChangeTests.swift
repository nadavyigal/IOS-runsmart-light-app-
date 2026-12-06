import Supabase
import XCTest
@testable import IOS_RunSmart_app

/// C8.15: the athlete skips or moves a coach-set workout. Covers who sees the actions (AC1, AC5),
/// the confirm and toast copy (AC2, AC3), the RPC parameters, the revision check before the RPC,
/// the error map (AC7), the 5 s hold, undo and outbox with the same request id (AC3), the free-day
/// list (AC7), and the athlete and coach tags (AC3).
@MainActor
final class AthleteCoachWorkoutChangeTests: XCTestCase {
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
    private let ownerID = UUID()

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: today))!
    }

    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{2068}", with: "").replacingOccurrences(of: "\u{2069}", with: "")
    }

    private func workout(_ offset: Int, locked: Bool = true, revision: Int? = 2, complete: Bool = false,
                         rest: Bool = false, change: String? = nil) -> WorkoutSummary {
        var row = WorkoutSummary(id: UUID(), scheduledDate: day(offset), planID: UUID(), weekday: "THU", date: "3",
                                 kind: .tempo, title: "Tempo run", distance: "8.2 km", detail: "", isToday: offset == 0,
                                 isComplete: complete)
        row.coachLocked = locked
        row.coachRevision = revision
        row.coachRest = rest
        row.athleteChange = change
        return row
    }

    private func change(_ action: AthleteCoachWorkoutAction, for row: WorkoutSummary,
                        to newDay: Date? = nil) -> AthleteCoachWorkoutChange {
        AthleteCoachWorkoutChange(id: UUID(), ownerID: ownerID, action: action,
                                  seen: AthleteCoachWorkoutRules.snapshot(of: row, calendar: calendar)!,
                                  newDateISO: newDay.map { AthleteCoachWorkoutRules.iso($0, calendar: calendar) },
                                  createdAt: today)
    }

    private func service(matching row: WorkoutSummary) -> MockAthleteCoachWorkoutService {
        let service = MockAthleteCoachWorkoutService()
        service.setSnapshot(AthleteCoachWorkoutRules.snapshot(of: row, calendar: calendar), for: row.id)
        return service
    }

    private func queue(_ service: MockAthleteCoachWorkoutService, tracker: SpyAnalytics? = nil,
                       defaults: UserDefaults? = nil,
                       session: (@MainActor () -> UUID?)? = nil) -> AthleteCoachWorkoutChanges {
        let suite = defaults ?? UserDefaults(suiteName: "c815-\(UUID().uuidString)")!
        let owner = ownerID
        let changes = AthleteCoachWorkoutChanges(service: service, window: .seconds(60), defaults: suite,
                                                 tracker: tracker ?? SpyAnalytics(), now: { self.today },
                                                 sessionUserID: session ?? { owner })
        changes.onSaved = {}
        return changes
    }

    // MARK: AC1 / AC5: who sees the actions

    func testActionsShowOnlyOnCoachSetFutureRowsWithV2() {
        let row = workout(1)
        XCTAssertTrue(AthleteCoachWorkoutRules.offersChange(row, v2Enabled: true, today: today, calendar: calendar))
        XCTAssertTrue(AthleteCoachWorkoutRules.offersChange(workout(0), v2Enabled: true, today: today, calendar: calendar))
        XCTAssertFalse(AthleteCoachWorkoutRules.offersChange(row, v2Enabled: false, today: today, calendar: calendar))
        // An athlete without a coach has no locked rows: nothing changes for them.
        XCTAssertFalse(AthleteCoachWorkoutRules.offersChange(workout(1, locked: false), v2Enabled: true,
                                                             today: today, calendar: calendar))
        XCTAssertFalse(AthleteCoachWorkoutRules.offersChange(workout(-1), v2Enabled: true, today: today, calendar: calendar))
        XCTAssertFalse(AthleteCoachWorkoutRules.offersChange(workout(1, complete: true), v2Enabled: true,
                                                             today: today, calendar: calendar))
        XCTAssertFalse(AthleteCoachWorkoutRules.offersChange(workout(1, rest: true), v2Enabled: true,
                                                             today: today, calendar: calendar))
        XCTAssertFalse(AthleteCoachWorkoutRules.offersChange(workout(1, revision: nil), v2Enabled: true,
                                                             today: today, calendar: calendar))
    }

    func testActionsReuseTheSharedComponentWithoutAmend() {
        let both = WorkoutPlanActions.athleteCoachSet(offersSkip: true, coachName: "Dana", onSkip: {}, onMove: {})
        XCTAssertEqual(both.items.map(\.id), ["skip", "moveDay"])
        XCTAssertEqual(both.items.map(\.title), ["Skip this one", "Move to a day"])
        let skipped = WorkoutPlanActions.athleteCoachSet(
            offersSkip: AthleteCoachWorkoutRules.offersSkip(workout(1, change: "skipped")),
            coachName: "Dana", onSkip: {}, onMove: {})
        XCTAssertEqual(skipped.items.map(\.id), ["moveDay"])
    }

    // MARK: AC2 / AC3 copy

    func testConfirmToastAndCaptionCopy() {
        XCTAssertEqual(AthleteCoachWorkoutCopy.confirmTitle, "Change it anyway?")
        XCTAssertEqual(plain(AthleteCoachWorkoutCopy.confirmBody("Dana")), "Dana set this workout. Dana will see the change.")
        XCTAssertEqual(plain(AthleteCoachWorkoutCopy.caption("Dana")), "Dana sees any change. Distance and pace are Dana's call.")
        XCTAssertEqual(plain(AthleteCoachWorkoutCopy.skippedToast("Dana")), "Skipped · Dana will see it")
        XCTAssertEqual(plain(AthleteCoachWorkoutCopy.movedToast(weekday: "Fri", coach: "Dana")), "Moved to Fri · Dana will see it")
        XCTAssertEqual(plain(AthleteCoachWorkoutCopy.moveTo(weekday: "Friday")), "Move to Friday")
        XCTAssertEqual(AthleteCoachWorkoutCopy.dateTaken, "That day already has a workout.")
        XCTAssertFalse(AthleteCoachWorkoutCopy.caption("Dana").lowercased().contains("your coach"))
    }

    // MARK: RPC parameters

    func testParamsEncodeEveryKeyWithNullDateForSkip() throws {
        let row = workout(1)
        let skip = change(.skip, for: row).params
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(skip)) as! [String: Any]
        XCTAssertEqual(Set(json.keys), ["p_id", "p_action", "p_new_date", "p_request_id"])
        XCTAssertTrue(json["p_new_date"] is NSNull)
        XCTAssertEqual(json["p_action"] as? String, "skip")

        let move = change(.move, for: row, to: day(4))
        XCTAssertEqual(move.params.p_new_date, "2026-12-07")
        XCTAssertEqual(move.params.p_action, "move")
        XCTAssertEqual(move.params.p_request_id, move.id)
        XCTAssertEqual(move.params.p_id, row.id)
    }

    // MARK: Revision check

    func testSendsWhenTheServerRowMatches() async {
        let row = workout(1)
        let service = service(matching: row)
        let outcome = await AthleteCoachWorkoutSender.send(change(.skip, for: row), using: service)
        XCTAssertEqual(outcome, .saved)
        XCTAssertEqual(service.sent.count, 1)
    }

    func testStaleRevisionSendsNothing() async {
        let row = workout(1)
        let service = MockAthleteCoachWorkoutService()
        service.setSnapshot(AthleteCoachWorkoutSnapshot(id: row.id, coachRevision: 3,
                                                        scheduledDate: AthleteCoachWorkoutRules.iso(row.scheduledDate, calendar: calendar)),
                            for: row.id)
        let outcome = await AthleteCoachWorkoutSender.send(change(.move, for: row, to: day(3)), using: service)
        XCTAssertEqual(outcome, .failed(.changedByCoach))
        XCTAssertTrue(service.sent.isEmpty)
    }

    func testCoachMovedOrDeletedTheRowSendsNothing() async {
        let row = workout(1)
        let moved = MockAthleteCoachWorkoutService()
        moved.setSnapshot(AthleteCoachWorkoutSnapshot(id: row.id, coachRevision: 2, scheduledDate: "2026-12-09"), for: row.id)
        let movedOutcome = await AthleteCoachWorkoutSender.send(change(.skip, for: row), using: moved)
        XCTAssertEqual(movedOutcome, .failed(.changedByCoach))
        XCTAssertTrue(moved.sent.isEmpty)

        let gone = MockAthleteCoachWorkoutService()
        let goneOutcome = await AthleteCoachWorkoutSender.send(change(.skip, for: row), using: gone)
        XCTAssertEqual(goneOutcome, .failed(.changedByCoach))
        XCTAssertTrue(gone.sent.isEmpty)
    }

    func testUnlockedOrRunRowSendsNothing() async {
        let row = workout(1)
        let iso = AthleteCoachWorkoutRules.iso(row.scheduledDate, calendar: calendar)
        let unlocked = MockAthleteCoachWorkoutService()
        unlocked.setSnapshot(AthleteCoachWorkoutSnapshot(id: row.id, coachRevision: 2, scheduledDate: iso, locked: false), for: row.id)
        let unlockedOutcome = await AthleteCoachWorkoutSender.send(change(.skip, for: row), using: unlocked)
        XCTAssertEqual(unlockedOutcome, .failed(.notLocked))

        let ran = MockAthleteCoachWorkoutService()
        ran.setSnapshot(AthleteCoachWorkoutSnapshot(id: row.id, coachRevision: 2, scheduledDate: iso, completed: true), for: row.id)
        let ranOutcome = await AthleteCoachWorkoutSender.send(change(.skip, for: row), using: ran)
        XCTAssertEqual(ranOutcome, .failed(.notEditable))
        XCTAssertTrue(unlocked.sent.isEmpty && ran.sent.isEmpty)
    }

    func testDuplicateAnswerCountsAsSaved() async {
        let row = workout(1)
        let service = service(matching: row)
        service.answer = "duplicate"
        let outcome = await AthleteCoachWorkoutSender.send(change(.skip, for: row), using: service)
        XCTAssertEqual(outcome, .saved)
    }

    // MARK: Error map (AC7)

    func testErrorMap() {
        func map(_ message: String, code: String = "P0001") -> AthleteCoachWorkoutError {
            AthleteCoachWorkoutError.map(PostgrestError(code: code, message: message))
        }
        XCTAssertEqual(map("date_taken"), .dateTaken)
        XCTAssertEqual(map("link_inactive"), .linkEnded)
        XCTAssertEqual(map("v2_unavailable"), .unavailable)
        XCTAssertEqual(map("workout_not_editable"), .notEditable)
        XCTAssertEqual(map("invalid_workout", code: "22023"), .notEditable)
        XCTAssertEqual(map("workout_not_locked"), .notLocked)
        XCTAssertEqual(map("workout_not_found", code: "P0002"), .notFound)
        XCTAssertEqual(map("Could not find the function", code: "PGRST202"), .rejected)
        XCTAssertEqual(AthleteCoachWorkoutError.map(URLError(.notConnectedToInternet)), .notSent)
        XCTAssertEqual(AthleteCoachWorkoutError.dateTaken.message(coach: "Dana"), "That day already has a workout.")
        XCTAssertEqual(plain(AthleteCoachWorkoutError.changedByCoach.message(coach: "Dana") ?? ""),
                       "Dana just changed this workout. Check the new version.")
        XCTAssertNil(AthleteCoachWorkoutError.notSent.message(coach: "Dana"))
    }

    // MARK: Hold, undo, outbox (AC3)

    func testUndoInsideTheWindowSendsNothing() async {
        let row = workout(1)
        let service = service(matching: row)
        let changes = queue(service)
        let item = change(.skip, for: row)
        changes.hold(item, toast: "Skipped")
        XCTAssertTrue(changes.isHeld(row.id))
        changes.undo(item.id)
        await changes.fire(item.id)
        XCTAssertFalse(changes.isHeld(row.id))
        XCTAssertTrue(service.sent.isEmpty)
        XCTAssertEqual(changes.consume(row.id), .undone)
    }

    func testFireAfterAccountChangeSendsNothingAndKeepsIt() async {
        let row = workout(1)
        let service = service(matching: row)
        var signedIn: UUID? = ownerID
        let changes = queue(service, session: { signedIn })
        let item = change(.move, for: row, to: day(5))
        changes.hold(item, toast: "Moved")
        signedIn = UUID()
        await changes.fire(item.id)
        XCTAssertTrue(service.sent.isEmpty)
        XCTAssertEqual(changes.pending.map(\.id), [item.id])
        XCTAssertEqual(changes.consume(row.id), .queued)
        signedIn = ownerID
        let saved = await changes.flush(ownerID: ownerID)
        XCTAssertEqual(saved, 1)
        XCTAssertEqual(service.sent.count, 1)
    }

    func testFireSendsTracksAndReloads() async {
        let row = workout(1)
        let service = service(matching: row)
        let spy = SpyAnalytics()
        let changes = queue(service, tracker: spy)
        var reloaded = 0
        changes.onSaved = { reloaded += 1 }
        let item = change(.move, for: row, to: day(5))
        changes.hold(item, toast: "Moved")
        await changes.fire(item.id)
        XCTAssertEqual(service.sent.map(\.p_action), ["move"])
        XCTAssertEqual(changes.consume(row.id), .saved)
        XCTAssertEqual(reloaded, 1)
        XCTAssertEqual(spy.events.map(\.name), ["athlete_changed_coach_workout"])
        XCTAssertEqual(spy.events.first?.properties["action"] as? String, "move")
    }

    func testNetworkFailureQueuesAndRetryKeepsTheRequestID() async throws {
        let row = workout(1)
        let service = service(matching: row)
        service.changeFailures = [URLError(.notConnectedToInternet)]
        let defaults = UserDefaults(suiteName: "c815-\(UUID().uuidString)")!
        let changes = queue(service, defaults: defaults)
        let item = change(.skip, for: row)
        changes.hold(item, toast: "Skipped")
        await changes.fire(item.id)
        XCTAssertEqual(changes.consume(row.id), .queued)
        XCTAssertTrue(changes.isPending(row.id))

        // A relaunch reads the outbox back.
        let relaunched = queue(service, defaults: defaults)
        XCTAssertTrue(relaunched.isPending(row.id))
        let saved = await relaunched.flush(ownerID: ownerID)
        XCTAssertEqual(saved, 1)
        XCTAssertFalse(relaunched.isPending(row.id))
        XCTAssertEqual(service.sent.map(\.p_request_id), [item.id, item.id])
    }

    func testFlushDropsAChangeTheCoachOvertook() async {
        let row = workout(1)
        let service = service(matching: row)
        service.changeFailures = [URLError(.timedOut)]
        let changes = queue(service)
        let item = change(.skip, for: row)
        changes.hold(item, toast: "Skipped")
        await changes.fire(item.id)
        XCTAssertTrue(changes.isPending(row.id))

        service.setSnapshot(AthleteCoachWorkoutSnapshot(id: row.id, coachRevision: 5,
                                                        scheduledDate: AthleteCoachWorkoutRules.iso(row.scheduledDate, calendar: calendar)),
                            for: row.id)
        let saved = await changes.flush(ownerID: ownerID)
        XCTAssertEqual(saved, 0)
        XCTAssertFalse(changes.isPending(row.id))
        XCTAssertEqual(changes.consume(row.id), .failed(.changedByCoach))
        XCTAssertEqual(service.sent.count, 1)
    }

    func testFlushSkipsOtherAccounts() async {
        let row = workout(1)
        let service = service(matching: row)
        service.changeFailures = [URLError(.timedOut)]
        let changes = queue(service)
        let item = change(.skip, for: row)
        changes.hold(item, toast: "Skipped")
        await changes.fire(item.id)
        let saved = await changes.flush(ownerID: UUID())
        XCTAssertEqual(saved, 0)
        XCTAssertTrue(changes.isPending(row.id))
    }

    // MARK: Free days (AC7)

    func testFreeDaysSkipTakenDaysAndThePast() {
        let row = workout(1)
        let planned = [row, workout(2, locked: false), workout(4, rest: true)]
        let days = AthleteCoachWorkoutRules.freeDays(moving: row, planned: planned, today: today, calendar: calendar)
        XCTAssertEqual(days.first, day(0))
        XCTAssertFalse(days.contains(day(1)))
        XCTAssertFalse(days.contains(day(2)))
        XCTAssertFalse(days.contains(day(4)))
        XCTAssertTrue(days.contains(day(3)))
        XCTAssertEqual(days.last, day(27))
        XCTAssertTrue(days.allSatisfy { $0 >= day(0) })
    }

    // MARK: Tags (AC3)

    func testAthleteTagSaysChangedByYou() {
        XCTAssertEqual(plain(CoachLockTag.text(coachName: "Dana", fromCoach: true, edited: false, rest: false,
                                               changedByYou: true)),
                       "From Dana · Changed by you")
        XCTAssertEqual(plain(CoachLockTag.text(coachName: "Dana", fromCoach: false, edited: false, rest: false)),
                       "Set by Dana")
        var moved = workout(1, change: "moved")
        moved.coachUpdatedAt = today
        XCTAssertFalse(moved.showsCoachUpdatedPill(now: today))
    }

    func testCoachTagSaysChangedByAthlete() {
        let base = CoachWorkoutSummary(id: UUID(), athleteID: UUID(), planID: UUID(), scheduledDate: "2026-12-04",
                                       type: "tempo", plannedDistance: 8, source: "coach", locked: true,
                                       coachRevision: 1, athleteChange: "moved", originalDate: "2026-12-01")
        let locale = Locale(identifier: "en_GB")
        XCTAssertEqual(plain(AthleteCoachWorkoutRules.coachTag(for: base, athlete: "Yoni", calendar: calendar,
                                                                locale: locale) ?? ""),
                       "Changed by Yoni · moved from Tue")
        var skipped = base
        skipped.athleteChange = "skipped"
        XCTAssertEqual(plain(AthleteCoachWorkoutRules.coachTag(for: skipped, athlete: "Yoni", calendar: calendar,
                                                                locale: locale) ?? ""),
                       "Changed by Yoni · skipped")
        var untouched = base
        untouched.athleteChange = nil
        XCTAssertNil(AthleteCoachWorkoutRules.coachTag(for: untouched, athlete: "Yoni", calendar: calendar))
    }

    func testDBWorkoutDecodesTheNewColumns() throws {
        let json = """
        {"id":"\(UUID())","plan_id":"\(UUID())","scheduled_date":"2026-12-04","type":"tempo","locked":true,
         "source":"coach","coach_revision":3,"athlete_change":"moved","original_date":"2026-12-01"}
        """
        let row = try JSONDecoder().decode(DBWorkout.self, from: Data(json.utf8))
        XCTAssertEqual(row.coachRevision, 3)
        XCTAssertEqual(row.athleteChange, "moved")
        XCTAssertEqual(row.originalDate, "2026-12-01")

        let old = try JSONDecoder().decode(DBWorkout.self, from: Data("""
        {"id":"\(UUID())","plan_id":"\(UUID())","scheduled_date":"2026-12-04","type":"easy"}
        """.utf8))
        XCTAssertNil(old.coachRevision)
        XCTAssertNil(old.athleteChange)
    }
}
