import Supabase
import XCTest
@testable import IOS_RunSmart_app

/// C8.11: eligibility before submit, skip reasons, the review summary, the pace warning, the RPC body
/// and the one all-or-nothing call.
@MainActor
final class CoachAssignTests: XCTestCase {
    private nonisolated final class SpyAnalytics: AnalyticsTracking, @unchecked Sendable {
        var events: [(name: String, properties: [String: Any])] = []
        func track(_ event: String, properties: [String: Any]) { events.append((event, properties)) }
        func identify(userId: String, traits: [String: Any]) {}
        func register(properties: [String: Any]) {}
        func unregister(_ key: String) {}
        func reset() {}
    }

    private nonisolated final class StubClubs: CoachClubRepository, @unchecked Sendable {
        let found: [CoachClub]
        let links: [UUID: UUID]
        init(_ found: [CoachClub], links: [UUID: UUID]) {
            self.found = found
            self.links = links
        }
        func clubs() async throws -> [CoachClub] { found }
        func memberships(clubIDs: Set<UUID>) async throws -> [UUID: UUID] { links }
        func createClub(_ draft: CoachClubDraft) async throws -> CoachClubCreated { throw URLError(.badURL) }
        func updateClub(id: UUID, draft: CoachClubDraft) async throws {}
        func deleteClub(id: UUID) async throws {}
        func moveAthlete(_ athleteID: UUID, to clubID: UUID) async throws {}
        func inviteCode(clubID: UUID) async throws -> String { "" }
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    /// Tue 1 Dec 2026, 09:00 UTC.
    private var today: Date { Date(timeIntervalSince1970: 1_796_115_600) }
    private let day = "2026-12-01"

    private let noa = UUID(), avi = UUID(), dana = UUID(), roi = UUID(), maya = UUID(), lior = UUID()

    private func athlete(_ id: UUID, _ name: String = "A", plan: Bool = true, v2: Bool? = true,
                         club: UUID? = nil) -> CoachAssignAthlete {
        CoachAssignAthlete(id: id, name: name, hasPlan: plan, isV2: v2, clubID: club)
    }

    private func workout(_ athlete: UUID, type: String = "easy", km: Double = 5, minutes: Int? = nil,
                         source: String? = "ai", locked: Bool = false, completed: Bool = false,
                         date: String? = nil) -> CoachWorkoutSummary {
        CoachWorkoutSummary(id: UUID(), athleteID: athlete, planID: UUID(), scheduledDate: date ?? day, type: type,
                            plannedDistance: km, plannedDurationMinutes: minutes, completed: completed,
                            source: source, locked: locked, coachRevision: 1)
    }

    private func run(_ athlete: UUID, at stamp: String = "2026-12-01T06:30:00Z") throws -> CoachRunSummary {
        try JSONDecoder().decode(CoachRunSummary.self, from: Data("""
        {"id":1,"athlete_id":"\(athlete)","completed_at":"\(stamp)","distance_km":5,"duration_seconds":1700}
        """.utf8))
    }

    // MARK: Eligibility (AC1)

    func testFreeDayAdds() {
        XCTAssertEqual(CoachAssignRules.eligibility(for: athlete(noa), workouts: [], ranThatDay: false), .adds)
    }

    func testSingleAIWorkoutIsReplacedWithItsName() {
        let result = CoachAssignRules.eligibility(for: athlete(noa), workouts: [workout(noa)], ranThatDay: false)
        XCTAssertEqual(result, .replaces("Easy 5 km"))
        XCTAssertEqual(result.label, "Replaces: \u{2068}Easy 5 km\u{2069}")
    }

    func testRestDayReadsReplacesRest() {
        let rest = workout(noa, type: "rest", km: 0)
        XCTAssertEqual(CoachAssignRules.eligibility(for: athlete(noa), workouts: [rest], ranThatDay: false), .replaces("Rest"))
    }

    func testTimeWorkoutNamesItsMinutes() {
        let tempo = workout(noa, type: "tempo", km: 0, minutes: 40)
        XCTAssertEqual(CoachAssignRules.replacedName(tempo), "Tempo 40 min")
    }

    func testNoPlanIsBlocked() {
        XCTAssertEqual(CoachAssignRules.eligibility(for: athlete(noa, plan: false), workouts: [], ranThatDay: false),
                       .blocked(.noPlan))
    }

    func testOldAppIsBlockedButUnknownIsNot() {
        XCTAssertEqual(CoachAssignRules.eligibility(for: athlete(noa, v2: false), workouts: [], ranThatDay: false),
                       .blocked(.v2Unavailable))
        XCTAssertEqual(CoachAssignRules.eligibility(for: athlete(noa, v2: nil), workouts: [], ranThatDay: false), .adds)
    }

    func testOldAppIsCheckedBeforePlanLikeTheServer() {
        XCTAssertEqual(CoachAssignRules.eligibility(for: athlete(noa, plan: false, v2: false), workouts: [], ranThatDay: false),
                       .blocked(.v2Unavailable))
    }

    func testCoachWorkoutOrLockedRowBlocks() {
        let coach = workout(noa, source: "coach", locked: true)
        XCTAssertEqual(CoachAssignRules.eligibility(for: athlete(noa), workouts: [coach], ranThatDay: false),
                       .blocked(.hasCoachWorkout))
        let lockedAI = workout(noa, source: "ai", locked: true)
        XCTAssertEqual(CoachAssignRules.eligibility(for: athlete(noa), workouts: [lockedAI], ranThatDay: false),
                       .blocked(.hasCoachWorkout))
        // The v1 read has no source: only `locked` can say it's the coach's.
        let v1 = workout(noa, source: nil)
        XCTAssertEqual(CoachAssignRules.eligibility(for: athlete(noa), workouts: [v1], ranThatDay: false),
                       .replaces("Easy 5 km"))
    }

    func testCoachWorkoutWinsOverAlreadyRanLikeTheServer() {
        let coach = workout(noa, source: "coach", locked: true, completed: true)
        XCTAssertEqual(CoachAssignRules.eligibility(for: athlete(noa), workouts: [coach], ranThatDay: true),
                       .blocked(.hasCoachWorkout))
    }

    func testRunOrCompletedWorkoutMeansAlreadyRan() {
        XCTAssertEqual(CoachAssignRules.eligibility(for: athlete(noa), workouts: [], ranThatDay: true),
                       .blocked(.alreadyRan))
        XCTAssertEqual(CoachAssignRules.eligibility(for: athlete(noa), workouts: [workout(noa, completed: true)], ranThatDay: false),
                       .blocked(.alreadyRan))
    }

    func testTwoRowsOnTheDayIsDateTaken() {
        XCTAssertEqual(CoachAssignRules.eligibility(for: athlete(noa), workouts: [workout(noa), workout(noa)], ranThatDay: false),
                       .blocked(.dateTaken))
    }

    // MARK: Skip reasons

    func testEverySkipReasonDecodesAndHasCopy() throws {
        for reason in CoachAssignSkipReason.allCases where reason != .other {
            let json = Data(#"{"added":[],"skipped":[{"athlete_id":"\#(noa)","reason":"\#(reason.rawValue)"}]}"#.utf8)
            let result = try JSONDecoder().decode(CoachAssignResult.self, from: json)
            XCTAssertEqual(result.skipped.first?.reason, reason)
            XCTAssertFalse(reason.phrase.isEmpty)
            XCTAssertEqual(reason.sentence.first?.isUppercase, true, reason.rawValue)
        }
    }

    func testSkipPhrasesMatchTheSpec() {
        XCTAssertEqual(CoachAssignSkipReason.noPlan.phrase, "no plan yet")
        XCTAssertEqual(CoachAssignSkipReason.hasCoachWorkout.phrase, "already has your workout that day")
        XCTAssertEqual(CoachAssignSkipReason.alreadyRan.phrase, "already ran that day")
        XCTAssertEqual(CoachAssignEligibility.blocked(.noPlan).label, "Can't add: no plan yet")
    }

    func testOldAppCopySaysCoachRunner() {
        let phrase = CoachAssignSkipReason.v2Unavailable.phrase
        XCTAssertTrue(phrase.contains("CoachRunner"))
        XCTAssertFalse(phrase.contains("RunSmart"))
    }

    func testUnknownReasonDecodesAsOther() throws {
        let json = Data(#"{"added":[],"skipped":[{"athlete_id":"\#(noa)","reason":"something_new"}]}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(CoachAssignResult.self, from: json).skipped.first?.reason, .other)
    }

    func testResultDecodesAddedRows() throws {
        let workoutID = UUID()
        let json = Data(#"""
        {"added":[{"athlete_id":"\#(noa)","workout_id":"\#(workoutID)","replaced":"easy"},
                  {"athlete_id":"\#(avi)","workout_id":"\#(workoutID)","replaced":null}],
         "skipped":[{"athlete_id":"\#(dana)","reason":"no_plan"}]}
        """#.utf8)
        let result = try JSONDecoder().decode(CoachAssignResult.self, from: json)
        XCTAssertEqual(result.added.map(\.replaced), ["easy", nil])
        let outcome = CoachAssignOutcome.make(result, names: [dana: "Dana"])
        XCTAssertEqual(outcome.title, "Added for 2. Skipped 1.")
        XCTAssertEqual(outcome.skipped.first?.name, "Dana")
        XCTAssertEqual(outcome.skipped.first?.reason.sentence, "No plan yet")
    }

    func testOutcomeFallsBackToAthleteForUnknownID() {
        let result = CoachAssignResult(added: [], skipped: [.init(athleteID: lior, reason: .linkInactive)])
        XCTAssertEqual(CoachAssignOutcome.make(result, names: [:]).skipped.first?.name, CoachAthleteNames.serverFallback)
    }

    // MARK: Review summary

    func testReviewCountsReplacementsAndListsScopeBlocks() {
        let athletes = [athlete(noa, "Noa", plan: false), athlete(avi, "Avi"), athlete(dana, "Dana"), athlete(roi, "Roi")]
        let eligibility: [UUID: CoachAssignEligibility] = [
            noa: .blocked(.noPlan), avi: .blocked(.hasCoachWorkout), dana: .replaces("Easy 5 km"), roi: .adds,
        ]
        let review = CoachAssignReview.make(
            selected: [athletes[2], athletes[3]], eligibility: eligibility, scope: athletes, pace: nil)
        XCTAssertEqual(review.count, 2)
        XCTAssertEqual(review.replacesCount, 1)
        XCTAssertEqual(review.replacesLine, "It replaces the planned workout for 1 of the 2.")
        XCTAssertEqual(review.blocked.map(\.name), ["Noa", "Avi"])
        XCTAssertEqual(review.blockedLine,
                       "2 can't get it: \u{2068}Noa\u{2069} (\u{2068}no plan yet\u{2069}), \u{2068}Avi\u{2069} (\u{2068}already has your workout that day\u{2069}).")
    }

    func testReviewReplacesAllUsesSpecLine() {
        let picks = [athlete(dana), athlete(roi)]
        let review = CoachAssignReview.make(
            selected: picks, eligibility: [dana: .replaces("Rest"), roi: .replaces("Easy 5 km")], scope: [], pace: nil)
        XCTAssertEqual(review.replacesLine, CoachAssignCopy.replacesAll)
        XCTAssertNil(review.blockedLine)
    }

    func testReviewIgnoresIneligibleSelections() {
        let review = CoachAssignReview.make(
            selected: [athlete(noa), athlete(roi)], eligibility: [noa: .blocked(.alreadyRan), roi: .adds],
            scope: [], pace: "5:00 /km")
        XCTAssertEqual(review.count, 1)
        XCTAssertNil(review.replacesLine)
        // One athlete: no one-pace warning.
        XCTAssertFalse(review.showsPaceWarning)
    }

    func testPaceWarningOnlyForSeveralAthletesWithPace() {
        let picks = [athlete(dana), athlete(roi)]
        let eligibility: [UUID: CoachAssignEligibility] = [dana: .adds, roi: .adds]
        XCTAssertEqual(CoachAssignReview.make(selected: picks, eligibility: eligibility, scope: [], pace: "5:00–5:30 /km").pace,
                       "5:00–5:30 /km")
        XCTAssertFalse(CoachAssignReview.make(selected: picks, eligibility: eligibility, scope: [], pace: nil).showsPaceWarning)
    }

    func testPaceTextFromFieldsAndSteps() {
        var draft = CoachWorkoutDraft(date: today)
        XCTAssertNil(CoachAssignRules.paceText(for: draft))
        draft.usesPace = true
        draft.paceFrom = 300
        draft.paceTo = 330
        XCTAssertEqual(CoachAssignRules.paceText(for: draft), "5:00–5:30 /km")
        draft.kind = .rest
        XCTAssertNil(CoachAssignRules.paceText(for: draft))

        var steps = CoachWorkoutDraft(date: today)
        steps.kind = .intervals
        steps.steps = .starter(.intervals)
        let hasPace = CoachAssignRules.paceText(for: steps)
        // The starter either has a rep pace or none; the text is a range in either case it exists.
        if let hasPace { XCTAssertTrue(hasPace.hasSuffix("/km")) }
    }

    func testReviewTitleCopy() {
        XCTAssertEqual(CoachAssignCopy.reviewTitle(name: "Track 6×800", date: "Tue 1 Dec", count: 10),
                       "Add '\u{2068}Track 6×800\u{2069}' on \u{2068}Tue 1 Dec\u{2069} for \u{2068}10 athletes\u{2069}.")
        XCTAssertEqual(CoachAssignCopy.athletes(1), "1 athlete")
    }

    // MARK: RPC body

    func testTemplateParamsSendOnlyTheTemplateID() throws {
        let template = CoachWorkoutTemplate(id: UUID(), name: "Easy", type: "easy", distance: 5, pace: 330)
        let params = CoachAssignParams(athleteIDs: [roi, noa], date: today, workout: .template(template), calendar: calendar)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(params)) as? [String: Any])
        XCTAssertEqual(json.count, 10, "every key is sent so PostgREST picks the 10-argument function")
        XCTAssertEqual(json["p_template_id"] as? String, template.id.uuidString)
        XCTAssertEqual(json["p_date"] as? String, day)
        XCTAssertTrue(json["p_type"] is NSNull)
        XCTAssertTrue(json["p_workout_structure"] is NSNull)
        XCTAssertEqual((json["p_athlete_ids"] as? [String])?.count, 2)
    }

    func testNewWorkoutParamsMatchASingleAdd() throws {
        var draft = CoachWorkoutDraft(date: today)
        draft.kind = .tempo
        draft.distanceText = "8"
        draft.usesPace = true
        draft.note = "Hold back on the first km"
        let params = CoachAssignParams(athleteIDs: [noa], date: today, workout: .new(draft), calendar: calendar)
        let single = draft.params(athleteID: noa, workoutID: UUID(), calendar: calendar)
        XCTAssertNil(params.p_template_id)
        XCTAssertEqual(params.p_type, single.p_type)
        XCTAssertEqual(params.p_distance, single.p_distance)
        XCTAssertEqual(params.p_pace, single.p_pace)
        XCTAssertEqual(params.p_notes, single.p_notes)
    }

    func testNewWorkoutStepsEncodeAsJSONObject() throws {
        var draft = CoachWorkoutDraft(date: today)
        draft.kind = .intervals
        draft.steps = .starter(.intervals)
        let params = CoachAssignParams(athleteIDs: [noa], date: today, workout: .new(draft), calendar: calendar)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(params)) as? [String: Any])
        XCTAssertTrue(json["p_workout_structure"] is [String: Any])
    }

    func testErrorMapping() {
        XCTAssertEqual(CoachAssignError.map(URLError(.notConnectedToInternet)), .offline)
        XCTAssertEqual(CoachAssignError.map(PostgrestError(message: "edit_conflict")), .conflict)
        XCTAssertEqual(CoachAssignError.map(PostgrestError(message: "template_not_found")), .templateGone)
        XCTAssertEqual(CoachAssignError.map(PostgrestError(message: "v2_unavailable")), .rejected)
        XCTAssertEqual(CoachAssignError.conflict.message, "Couldn't add the workout. Nothing changed for anyone. Try again.")
        XCTAssertEqual(CoachAssignError.offline.message, "Adding to several athletes needs a connection.")
    }

    // MARK: Model

    private func model(template: CoachWorkoutTemplate? = nil, service: MockCoachAssignService = MockCoachAssignService(),
                       clubs: (any CoachClubRepository)? = nil, tracker: SpyAnalytics = SpyAnalytics()) throws -> CoachAssignModel {
        let joined = Date(timeIntervalSince1970: 1_790_000_000)
        let reads = MockCoachReadService(
            athletes: [
                CoachAthleteSummary(athleteID: noa, displayName: "Noa", linkedAt: joined, hasActivePlan: false),
                CoachAthleteSummary(athleteID: avi, displayName: "Avi", linkedAt: joined, hasActivePlan: true),
                CoachAthleteSummary(athleteID: dana, displayName: "Dana", linkedAt: joined, hasActivePlan: true),
                CoachAthleteSummary(athleteID: roi, displayName: "Roi", linkedAt: joined, hasActivePlan: true),
                CoachAthleteSummary(athleteID: maya, displayName: "Maya", linkedAt: joined, hasActivePlan: true),
            ],
            workoutResults: [
                workout(avi, source: "coach", locked: true),
                workout(dana),
                workout(maya, date: "2026-12-02"),
            ],
            runResults: [try run(roi)]
        )
        return CoachAssignModel(
            template: template, today: today, calendar: calendar, service: service, reads: reads,
            rosterStatus: { [:] }, clubs: clubs, templates: MockCoachTemplateService(), tracker: tracker)
    }

    private var easyPace: CoachWorkoutTemplate {
        CoachWorkoutTemplate(id: UUID(), name: "Easy 5 km", type: "easy", distance: 5, pace: 330,
                             notes: "Easy run · 5 km · 5:30–5:30 /km")
    }

    func testModelBuildsEligibilityForTheDay() async throws {
        let m = try model(template: easyPace)
        XCTAssertEqual(m.step, .date)
        await m.next()
        XCTAssertEqual(m.step, .athletes)
        XCTAssertEqual(m.dayLoad, .loaded)
        XCTAssertEqual(m.eligibility[noa], .blocked(.noPlan))
        XCTAssertEqual(m.eligibility[avi], .blocked(.hasCoachWorkout))
        XCTAssertEqual(m.eligibility[dana], .replaces("Easy 5 km"))
        XCTAssertEqual(m.eligibility[roi], .blocked(.alreadyRan))
        // Maya's workout is on another day: free on this one.
        XCTAssertEqual(m.eligibility[maya], .adds)
        XCTAssertEqual(m.athletes.map(\.name), ["Avi", "Dana", "Maya", "Noa", "Roi"])
    }

    func testIneligibleAthletesCannotBeSelected() async throws {
        let m = try model(template: easyPace)
        await m.next()
        m.toggle(noa)
        XCTAssertTrue(m.selected.isEmpty)
        m.toggle(dana)
        XCTAssertEqual(m.selected, [dana])
    }

    func testSelectAllPicksEligibleAndReviewListsTheRest() async throws {
        let m = try model(template: easyPace)
        await m.next()
        m.toggleAll()
        XCTAssertEqual(m.selected, [dana, maya])
        XCTAssertTrue(m.canGoNext)
        await m.next()
        XCTAssertEqual(m.step, .review)
        let review = m.review
        XCTAssertEqual(review.count, 2)
        XCTAssertEqual(review.replacesCount, 1)
        XCTAssertEqual(Set(review.blocked.map(\.name)), ["Noa", "Avi", "Roi"])
        XCTAssertEqual(review.pace, "5:30 /km")
        m.toggleAll()
        XCTAssertTrue(m.selected.isEmpty)
    }

    func testManualPicksDoNotListOthersInReview() async throws {
        let m = try model(template: easyPace)
        await m.next()
        m.toggle(dana)
        XCTAssertTrue(m.review.blocked.isEmpty)
        XCTAssertFalse(m.review.showsPaceWarning)
    }

    func testClubChipSelectsEligibleMembers() async throws {
        let track = CoachClub(id: UUID(), name: "Track", mode: .individual)
        let beginners = CoachClub(id: UUID(), name: "Beginners", mode: .individual)
        let clubs = StubClubs([track, beginners], links: [dana: track.id, maya: beginners.id, noa: track.id])
        let m = try model(template: easyPace, clubs: clubs)
        await m.next()
        XCTAssertTrue(m.showsClubChips)
        m.selectClub(track.id)
        XCTAssertEqual(m.selected, [dana])
        XCTAssertTrue(m.isClubSelected(track.id))
        XCTAssertEqual(m.review.blocked.map(\.name), ["Noa"])
    }

    func testSubmitSendsOneCallForTheEligibleSet() async throws {
        let service = MockCoachAssignService(result: CoachAssignResult(
            added: [.init(athleteID: dana, workoutID: UUID(), replaced: "easy"),
                    .init(athleteID: maya, workoutID: UUID(), replaced: nil)],
            skipped: [.init(athleteID: avi, reason: .hasCoachWorkout)]))
        let tracker = SpyAnalytics()
        let template = easyPace
        let m = try model(template: template, service: service, tracker: tracker)
        await m.next()
        m.toggleAll()
        await m.next()
        XCTAssertTrue(m.canSubmit)
        await m.send()
        XCTAssertEqual(service.calls.count, 1)
        XCTAssertEqual(Set(service.calls[0].p_athlete_ids), [dana, maya])
        XCTAssertEqual(service.calls[0].p_template_id, template.id)
        XCTAssertEqual(service.calls[0].p_date, day)
        guard case .done(let outcome) = m.submit else { return XCTFail("expected a result") }
        XCTAssertEqual(outcome.title, "Added for 2. Skipped 1.")
        XCTAssertEqual(outcome.skipped.first?.name, "Avi")
        XCTAssertEqual(tracker.events.first?.name, "coach_assign_done")
        XCTAssertEqual(tracker.events.first?.properties["added"] as? Int, 2)
        XCTAssertEqual(tracker.events.first?.properties["skipped"] as? Int, 1)
    }

    func testOfflineIsBlockedWithoutACall() async throws {
        let service = MockCoachAssignService()
        let m = try model(template: easyPace, service: service)
        await m.next()
        m.toggle(dana)
        await m.next()
        m.isOnline = false
        XCTAssertFalse(m.canSubmit)
        await m.send()
        XCTAssertTrue(service.calls.isEmpty)
        XCTAssertEqual(m.submit, .failed(.offline))
    }

    func testConflictFailsEveryoneAndAllowsRetry() async throws {
        let service = MockCoachAssignService(failure: PostgrestError(message: "edit_conflict"))
        let m = try model(template: easyPace, service: service)
        await m.next()
        m.toggle(dana)
        await m.next()
        await m.send()
        XCTAssertEqual(m.submit, .failed(.conflict))
        m.dismissFailure()
        XCTAssertEqual(m.submit, .idle)
        XCTAssertEqual(m.step, .review)
        service.failure = nil
        await m.send()
        XCTAssertEqual(service.calls.count, 2)
    }

    func testDeletedTemplateGoesBackToWorkoutStep() async throws {
        let service = MockCoachAssignService(failure: PostgrestError(message: "template_not_found"))
        let m = try model(template: easyPace, service: service)
        await m.next()
        m.toggle(dana)
        await m.next()
        await m.send()
        m.dismissFailure()
        XCTAssertEqual(m.step, .workout)
        XCTAssertNil(m.workout)
    }

    func testNewWorkoutFlowStartsAtWorkoutStep() async throws {
        let m = try model()
        XCTAssertEqual(m.step, .workout)
        XCTAssertFalse(m.canGoNext)
        XCTAssertFalse(m.canGoBack)
        var draft = CoachWorkoutDraft(date: today)
        draft.kind = .long
        m.choose(.new(draft))
        XCTAssertTrue(m.canGoNext)
        await m.next()
        XCTAssertEqual(m.step, .date)
        XCTAssertTrue(m.canGoBack)
        m.back()
        XCTAssertEqual(m.step, .workout)
    }

    func testDateOutsideRangeCannotContinue() throws {
        let m = try model(template: easyPace)
        m.date = calendar.date(byAdding: .day, value: 28, to: m.today)!
        XCTAssertFalse(m.canGoNext)
        m.date = calendar.date(byAdding: .day, value: 27, to: m.today)!
        XCTAssertTrue(m.canGoNext)
    }

    func testChangingTheDayDropsPicksThatNoLongerFit() async throws {
        let m = try model(template: easyPace)
        await m.next()
        m.toggle(maya)
        m.back()
        // On 2 Dec the mock still returns Maya's workout dated 2 Dec, so she has one to replace.
        m.date = calendar.date(byAdding: .day, value: 1, to: m.today)!
        await m.next()
        XCTAssertEqual(m.eligibility[maya], .replaces("Easy 5 km"))
        XCTAssertEqual(m.selected, [maya])
    }

    func testEditorPickModeReturnsDraftWithoutDate() async {
        var picked: CoachWorkoutDraft?
        let editor = CoachWorkoutEditorModel(assigning: nil, today: today, calendar: calendar) { picked = $0 }
        XCTAssertTrue(editor.isPicking)
        XCTAssertEqual(editor.title, CoachAssignCopy.newWorkout)
        XCTAssertNil(editor.errors[.date])
        let result = await editor.save()
        XCTAssertEqual(result, .saved)
        XCTAssertNotNil(picked)
    }
}
