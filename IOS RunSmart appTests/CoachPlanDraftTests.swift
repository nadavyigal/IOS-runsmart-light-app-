import Supabase
import XCTest
@testable import IOS_RunSmart_app

/// C8.6: the D1 inputs and their inline errors (16-week cap, per-distance minimums from
/// `GroupPlanRules`), the cap / paused / offline / open-draft states of the setup sheet, the
/// drafting center (leavable, third-failure line, lost connection, banner), the analytics
/// events, the edge function's answers, and INV-5 (only Coach* files know draft versions).
@MainActor
final class CoachPlanDraftTests: XCTestCase {
    private nonisolated final class SpyAnalytics: AnalyticsTracking, @unchecked Sendable {
        var events: [(name: String, properties: [String: Any])] = []
        func track(_ event: String, properties: [String: Any]) { events.append((event, properties)) }
        func identify(userId: String, traits: [String: Any]) {}
        func register(properties: [String: Any]) {}
        func unregister(_ key: String) {}
        func reset() {}
    }

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Jerusalem")!
        calendar.firstWeekday = 2
        return calendar
    }()

    private var today: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 10))! }
    private func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: today))! }
    private let athleteID = UUID()

    private func inputs(_ goal: CoachPlanDraftGoal? = .tenK, raceIn days: Int = 70, notes: String = "") -> CoachPlanDraftInputs {
        CoachPlanDraftInputs(goal: goal, raceDate: day(1 + days), runsPerWeek: 3, level: .beginner, startDate: day(1), notes: notes)
    }

    private func errors(_ inputs: CoachPlanDraftInputs) -> [CoachPlanDraftField: String] {
        inputs.errors(today: today, athlete: "Yoni", calendar: calendar)
    }

    // MARK: Inline errors (AC1, §C.10 e)

    func testSixteenWeekCapIsAnInlineError() {
        // Start + 111 days is the last day of week 16; one more day makes it 17 weeks.
        XCTAssertEqual(inputs(raceIn: 111).weeks(calendar: calendar), 16)
        XCTAssertNil(errors(inputs(raceIn: 111))[.raceDate])
        XCTAssertEqual(inputs(raceIn: 112).weeks(calendar: calendar), 17)
        XCTAssertEqual(errors(inputs(raceIn: 112))[.raceDate], "Plans can be up to 16 weeks.")
    }

    func testPerDistanceMinimumsComeFromGroupPlanRules() {
        for goal in [CoachPlanDraftGoal.fiveK, .tenK, .half, .marathon] {
            let minimum = GroupPlanRules.minWeeksBeforeRace[goal.rawValue]!
            let justEnough = inputs(goal, raceIn: (minimum - 1) * 7)
            XCTAssertEqual(justEnough.weeks(calendar: calendar), minimum)
            XCTAssertNil(errors(justEnough)[.raceDate], goal.rawValue)
            let tooSoon = inputs(goal, raceIn: (minimum - 1) * 7 - 1)
            XCTAssertEqual(errors(tooSoon)[.raceDate],
                           BidiText.fill("{Goal} needs at least {n} weeks. Pick a later race date or a shorter goal.",
                                         ["Goal": goal.label, "n": String(minimum)]), goal.rawValue)
        }
    }

    func testRaceInThePastAndRaceBeforeStart() {
        var past = inputs()
        past.raceDate = day(-3)
        XCTAssertEqual(errors(past)[.raceDate], GroupPlanRules.pastDateMessage)
        var beforeStart = inputs()
        beforeStart.raceDate = day(0)
        XCTAssertEqual(errors(beforeStart)[.raceDate], CoachPlanDraftCopy.tooSoon(goal: "10K", weeks: 6))
    }

    func testGeneralFitnessIgnoresTheRaceDate() {
        var general = inputs(.general, raceIn: 400)
        XCTAssertEqual(general.weeks(calendar: calendar), 8)
        XCTAssertTrue(errors(general).isEmpty)
        general.raceDate = day(-10)
        XCTAssertTrue(errors(general).isEmpty)
    }

    func testNoGoalShowsTheHintAndNotesHaveALimit() {
        XCTAssertEqual(errors(inputs(nil))[.goal], BidiText.fill("Pick a goal for {Athlete}", ["Athlete": "Yoni"]))
        XCTAssertNil(errors(inputs(notes: String(repeating: "a", count: 300)))[.notes])
        XCTAssertEqual(errors(inputs(notes: String(repeating: "a", count: 301)))[.notes], "Keep notes under 300 characters.")
    }

    func testRequestCarriesOnlyTheD1Fields() throws {
        let request = try XCTUnwrap(inputs(notes: "  knee history  ").request(athleteID: athleteID, calendar: calendar))
        XCTAssertEqual(request, CoachPlanDraftRequest(
            athleteId: athleteID.uuidString.lowercased(), goal: "10k", raceDate: "2027-02-18", runsPerWeek: 3,
            level: "beginner", startDate: "2026-12-10", notes: "knee history"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["athleteId", "goal", "raceDate", "runsPerWeek", "level", "startDate", "notes"])

        let general = try XCTUnwrap(inputs(.general).request(athleteID: athleteID, calendar: calendar))
        XCTAssertNil(general.raceDate)
        XCTAssertNil(inputs(nil).request(athleteID: athleteID, calendar: calendar))
    }

    // MARK: Prefill (AC1)

    func testPrefillFromGroupSettings() {
        let group = GroupPlanSettings(goal: "distance", targetDistance: "half-marathon", raceDate: day(70),
                                      level: "intermediate", runsPerWeek: 7)
        let prefilled = CoachPlanDraftInputs.prefill(group: group, plan: nil, today: today, calendar: calendar)
        XCTAssertEqual(prefilled.goal, .half)
        XCTAssertEqual(prefilled.raceDate, day(70))
        XCTAssertEqual(prefilled.level, .intermediate)
        XCTAssertEqual(prefilled.runsPerWeek, 6, "clamped to D1's 2–6")
        XCTAssertEqual(prefilled.startDate, day(1), "start defaults to tomorrow")
    }

    func testPrefillFromTheAthletesPlanThenEmpty() {
        let plan = CoachPlanSummary(id: UUID(), athleteID: athleteID, title: "10K", startDate: "2026-11-01",
                                    endDate: "2027-02-14", targetDistance: 10, targetTime: nil)
        let prefilled = CoachPlanDraftInputs.prefill(group: nil, plan: plan, today: today, calendar: calendar)
        XCTAssertEqual(prefilled.goal, .tenK)
        XCTAssertEqual(CoachReadDay.iso(prefilled.raceDate, calendar: calendar), "2027-02-14")

        let empty = CoachPlanDraftInputs.prefill(group: nil, plan: nil, today: today, calendar: calendar)
        XCTAssertNil(empty.goal)
        XCTAssertEqual(empty.runsPerWeek, 3)
    }

    // MARK: Copy (AC3, AC4)

    func testQuotaAndCapCopy() {
        XCTAssertEqual(CoachPlanDraftCopy.quotaLine(remaining: 4, limit: 5), "4 of 5 AI drafts left today")
        XCTAssertEqual(CoachPlanDraftCopy.capReached(limit: 5),
                       "You've used today's 5 AI drafts. Try again tomorrow, or build the plan yourself.")
        XCTAssertEqual(CoachPlanDraftCopy.paused, "Drafting is paused. You can build the plan yourself from the calendar.")
    }

    func testThirdFailureInARowAddsTheBuildYourselfLine() {
        XCTAssertEqual(CoachPlanDraftCopy.failure(consecutive: 1), ["Couldn't draft. Try again."])
        XCTAssertEqual(CoachPlanDraftCopy.failure(consecutive: 2), ["Couldn't draft. Try again."])
        XCTAssertEqual(CoachPlanDraftCopy.failure(consecutive: 3),
                       ["Couldn't draft. Try again.", "Still not working. You can build the plan yourself from the calendar."])
    }

    func testNewCopyUsesTheBrandName() {
        XCTAssertEqual(CoachPlanDraftCopy.notesLabel(), BidiText.fill("Notes for {App}", ["App": RunSmartBrand.appName]))
    }

    // MARK: Setup model

    private func setupModel(_ service: MockCoachPlanDraftService, center: CoachPlanDraftCenter? = nil,
                            group: GroupPlanSettings? = nil) -> CoachPlanDraftSetupModel {
        CoachPlanDraftSetupModel(athleteID: athleteID, athleteName: "Yoni", today: today, calendar: calendar,
                                 service: service, center: center ?? CoachPlanDraftCenter(service: service, tracker: SpyAnalytics()),
                                 loadPrefill: { (group, nil) })
    }

    private var tenKGroup: GroupPlanSettings {
        GroupPlanSettings(goal: "distance", targetDistance: "10k", raceDate: day(70), level: "beginner", runsPerWeek: 3)
    }

    func testLoadedModelShowsTheQuotaLineAndCanDraft() async {
        let service = MockCoachPlanDraftService()
        service.currentQuota = CoachPlanDraftQuota(used: 1, limit: 5)
        let model = setupModel(service, group: tenKGroup)
        XCTAssertFalse(model.canDraft, "nothing before the load")
        await model.load()
        XCTAssertEqual(model.inputs.goal, .tenK)
        XCTAssertEqual(model.quotaLine, "4 of 5 AI drafts left today")
        XCTAssertNil(model.notice)
        XCTAssertTrue(model.canDraft)
    }

    func testOfflineDisablesDraftPlanWithItsCopy() async {
        let model = setupModel(MockCoachPlanDraftService(), group: tenKGroup)
        await model.load()
        model.isOnline = false
        XCTAssertEqual(model.notice, "Drafting needs a connection.")
        XCTAssertFalse(model.canDraft)
        XCTAssertFalse(model.draft())
    }

    func testAIFlagOffShowsThePausedCopy() async {
        let service = MockCoachPlanDraftService()
        service.aiEnabled = false
        let model = setupModel(service, group: tenKGroup)
        await model.load()
        XCTAssertEqual(model.notice, CoachPlanDraftCopy.paused)
        XCTAssertNil(model.quotaLine)
        XCTAssertFalse(model.canDraft)
    }

    func testCapReachedShowsTheCapCopyAndDisables() async {
        let service = MockCoachPlanDraftService()
        service.currentQuota = CoachPlanDraftQuota(used: 5, limit: 5)
        let model = setupModel(service, group: tenKGroup)
        await model.load()
        XCTAssertEqual(model.notice, CoachPlanDraftCopy.capReached(limit: 5))
        XCTAssertNil(model.quotaLine)
        XCTAssertFalse(model.canDraft)
    }

    func testInlineErrorsBlockDraftPlan() async {
        let model = setupModel(MockCoachPlanDraftService(), group: tenKGroup)
        await model.load()
        model.inputs.raceDate = day(200)
        XCTAssertEqual(model.errors[.raceDate], CoachPlanDraftCopy.maxWeeks)
        XCTAssertFalse(model.canDraft)
    }

    func testAnOpenDraftOffersOpenItAndStartOver() async {
        let service = MockCoachPlanDraftService()
        let open = UUID()
        service.open = open
        service.outcomes = [.success(.drafted(versionID: UUID(), quota: nil))]
        let center = CoachPlanDraftCenter(service: service, tracker: SpyAnalytics())
        let model = setupModel(service, center: center, group: tenKGroup)
        await model.load()
        XCTAssertTrue(model.showsOpenDraft)
        XCTAssertEqual(model.openDraftID, open)
        XCTAssertFalse(model.canDraft, "one open draft per athlete")
        XCTAssertTrue(model.canStartOver)

        let started = await model.startOver()
        XCTAssertTrue(started)
        XCTAssertEqual(service.discarded, [open])
        await center.wait(for: athleteID)
        XCTAssertEqual(service.requests.count, 1)
    }

    func testPrefillNeverOverwritesTheCoachsEdits() async {
        let model = setupModel(MockCoachPlanDraftService(), group: tenKGroup)
        model.inputs.goal = .marathon
        await model.load()
        XCTAssertEqual(model.inputs.goal, .marathon)
    }

    // MARK: Drafting center (AC2, AC3, AC6)

    func testADraftIsLeavableEndsReadyAndShowsTheBanner() async {
        let service = MockCoachPlanDraftService()
        let version = UUID()
        service.outcomes = [.success(.drafted(versionID: version, quota: CoachPlanDraftQuota(used: 2, limit: 5)))]
        let spy = SpyAnalytics()
        var clock = today
        let center = CoachPlanDraftCenter(service: service, tracker: spy, now: { clock })
        center.visibleAthleteID = athleteID

        XCTAssertTrue(center.start(inputs().request(athleteID: athleteID, calendar: calendar)!,
                                   athleteID: athleteID, athleteName: "Yoni"))
        XCTAssertTrue(center.isDrafting(athleteID))
        XCTAssertFalse(center.start(inputs().request(athleteID: athleteID, calendar: calendar)!,
                                    athleteID: athleteID, athleteName: "Yoni"), "one draft at a time")
        clock = today.addingTimeInterval(42)
        center.visibleAthleteID = nil  // the coach left the athlete page
        await center.wait(for: athleteID)

        XCTAssertEqual(center.job(for: athleteID)?.phase, .ready(versionID: version))
        XCTAssertEqual(center.banner?.athleteID, athleteID)
        XCTAssertEqual(center.quota, CoachPlanDraftQuota(used: 2, limit: 5))
        XCTAssertEqual(spy.events.map(\.name), ["plan_draft_requested", "plan_draft_result"])
        XCTAssertTrue(spy.events[0].properties.isEmpty)
        XCTAssertEqual(spy.events[1].properties["ok"] as? Bool, true)
        XCTAssertEqual(spy.events[1].properties["seconds"] as? Int, 42)

        center.visibleAthleteID = athleteID
        XCTAssertNil(center.banner, "the athlete page shows its own card instead")
        center.visibleAthleteID = nil
        center.dismissBanner(athleteID)
        XCTAssertNil(center.banner)
    }

    func testFailuresCountInARowAndASuccessResetsThem() async {
        let service = MockCoachPlanDraftService()
        service.outcomes = [.success(.failed), .success(.failed), .success(.failed),
                            .success(.drafted(versionID: UUID(), quota: nil)), .success(.failed)]
        let spy = SpyAnalytics()
        let center = CoachPlanDraftCenter(service: service, tracker: spy)
        let request = inputs().request(athleteID: athleteID, calendar: calendar)!
        var phases: [CoachPlanDraftCenter.Phase?] = []
        for _ in 0..<5 {
            center.start(request, athleteID: athleteID, athleteName: "Yoni")
            await center.wait(for: athleteID)
            phases.append(center.job(for: athleteID)?.phase)
        }
        XCTAssertEqual(phases[0], .failed(consecutive: 1))
        XCTAssertEqual(phases[2], .failed(consecutive: 3))
        if case .ready = phases[3] {} else { XCTFail("expected ready") }
        XCTAssertEqual(phases[4], .failed(consecutive: 1))
        XCTAssertEqual(spy.events.filter { $0.name == "plan_draft_result" }.compactMap { $0.properties["ok"] as? Bool },
                       [false, false, false, true, false])
    }

    func testRefusalsBecomeTheirStates() async {
        let service = MockCoachPlanDraftService()
        let open = UUID()
        service.outcomes = [.success(.paused), .success(.capReached(CoachPlanDraftQuota(used: 5, limit: 5))), .success(.openDraft(open))]
        let center = CoachPlanDraftCenter(service: service, tracker: SpyAnalytics())
        let request = inputs().request(athleteID: athleteID, calendar: calendar)!
        var phases: [CoachPlanDraftCenter.Phase?] = []
        for _ in 0..<3 {
            center.start(request, athleteID: athleteID, athleteName: "Yoni")
            await center.wait(for: athleteID)
            phases.append(center.job(for: athleteID)?.phase)
        }
        XCTAssertEqual(phases, [.paused, .capReached(limit: 5), .openDraft(versionID: open)])
    }

    func testALostConnectionWaitsAndPicksUpTheSavedDraft() async {
        let service = MockCoachPlanDraftService()
        service.outcomes = [.failure(URLError(.networkConnectionLost))]
        let saved = UUID()
        var polls = 0
        let center = CoachPlanDraftCenter(service: service, tracker: SpyAnalytics(), sleep: { _ in
            polls += 1
            if polls == 2 { service.open = saved }
        })
        center.start(inputs().request(athleteID: athleteID, calendar: calendar)!, athleteID: athleteID, athleteName: "Yoni")
        await center.wait(for: athleteID)
        XCTAssertEqual(center.job(for: athleteID)?.phase, .ready(versionID: saved))
    }

    func testALostConnectionThatNeverFindsADraftFails() async {
        let service = MockCoachPlanDraftService()
        service.outcomes = [.failure(URLError(.timedOut))]
        let center = CoachPlanDraftCenter(service: service, tracker: SpyAnalytics(), sleep: { _ in })
        center.start(inputs().request(athleteID: athleteID, calendar: calendar)!, athleteID: athleteID, athleteName: "Yoni")
        await center.wait(for: athleteID)
        XCTAssertEqual(center.job(for: athleteID)?.phase, .failed(consecutive: 1))
    }

    // MARK: Wire

    func testEdgeAnswersMapToOutcomes() throws {
        func outcome(_ json: String) throws -> CoachPlanDraftOutcome {
            CoachPlanDraftOutcome(try JSONDecoder().decode(CoachPlanDraftResponse.self, from: Data(json.utf8)))
        }
        let id = UUID()
        XCTAssertEqual(try outcome(#"{"ok":true,"versionId":"\#(id.uuidString)","weeks":12,"workouts":36,"quota":{"used":1,"limit":5,"remaining":4}}"#),
                       .drafted(versionID: id, quota: CoachPlanDraftQuota(used: 1, limit: 5)))
        XCTAssertEqual(try outcome(#"{"ok":false,"error":"drafting_paused","message":"Drafting is paused.","skipped":true}"#), .paused)
        XCTAssertEqual(try outcome(#"{"ok":false,"error":"cap_reached","quota":{"used":5,"limit":5,"remaining":0}}"#),
                       .capReached(CoachPlanDraftQuota(used: 5, limit: 5)))
        XCTAssertEqual(try outcome(#"{"ok":false,"error":"open_draft_exists","versionId":"\#(id.uuidString)"}"#), .openDraft(id))
        XCTAssertEqual(try outcome(#"{"ok":false,"error":"draft_failed"}"#), .failed)
        XCTAssertEqual(try outcome(#"{"ok":false,"error":"v2_unavailable"}"#), .failed)
    }

    func testRPCShapesForTheOpenDraftAndQuota() throws {
        let id = UUID()
        XCTAssertEqual(CoachPlanDraftDecoding.versionID(from: Data(#""\#(id.uuidString)""#.utf8)), id)
        XCTAssertEqual(CoachPlanDraftDecoding.versionID(from: Data(#"{"version_id":"\#(id.uuidString)"}"#.utf8)), id)
        XCTAssertEqual(CoachPlanDraftDecoding.versionID(from: Data(#"[{"id":"\#(id.uuidString)"}]"#.utf8)), id)
        XCTAssertNil(CoachPlanDraftDecoding.versionID(from: Data("null".utf8)))
        XCTAssertNil(CoachPlanDraftDecoding.versionID(from: Data("[]".utf8)))
        XCTAssertEqual(try CoachPlanDraftDecoding.one(CoachPlanDraftQuota.self, from: Data(#"{"used":2,"limit":5,"remaining":3}"#.utf8)),
                       CoachPlanDraftQuota(used: 2, limit: 5))
        XCTAssertEqual(try CoachPlanDraftDecoding.one(CoachPlanDraftQuota.self, from: Data(#"[{"used":0,"limit":5}]"#.utf8)).remaining, 5)
    }

    func testDraftWeeksForTheReadOnlyView() {
        func workout(_ date: String, _ km: Double, _ phase: String? = "build",
                     changed: Bool = false) -> CoachPlanVersionWorkout {
            CoachPlanVersionWorkout(scheduledDate: date, type: "easy", distance: km, duration: nil, notes: nil,
                                    trainingPhase: phase, coachChanged: changed)
        }
        let weeks = CoachPlanDraftWeek.weeks(from: [
            workout("2026-12-17", 6, changed: true), workout("2026-12-14", 4, "base"),
            workout("2026-12-21", 5), workout("2026-12-19", 2.5, changed: true),
        ], calendar: calendar)
        XCTAssertEqual(weeks.map(\.runs), [3, 1])
        XCTAssertEqual(weeks[0].km, 12.5)
        XCTAssertEqual(weeks[0].phase, "Base")
        XCTAssertEqual(weeks[0].coachChanges, 2)
        XCTAssertEqual(CoachReadDay.iso(weeks[1].end, calendar: calendar), "2026-12-27")
        XCTAssertTrue(weeks[0].line(calendar: calendar).hasPrefix("Week 1 · "))
        XCTAssertTrue(weeks[0].line(calendar: calendar).hasSuffix(" · 3 runs · 12.5 km"))
        XCTAssertTrue(weeks[1].line(calendar: calendar).hasSuffix(" · 1 run · 5 km"))
        XCTAssertTrue(weeks[0].accessibilityLabel(calendar: calendar).contains("2 of your changes"))
    }

    func testAnalyticsEventsCarryNoContent() {
        XCTAssertEqual(CoachV2Analytics.Event.planDraftRequested.name, "plan_draft_requested")
        XCTAssertTrue(CoachV2Analytics.Event.planDraftRequested.properties.isEmpty)
        let result = CoachV2Analytics.Event.planDraftResult(ok: false, seconds: 61)
        XCTAssertEqual(result.name, "plan_draft_result")
        XCTAssertEqual(result.properties, ["ok": .flag(false), "seconds": .seconds(61)])
        let published = CoachV2Analytics.Event.planPublished(weeks: 12, workouts: 46, editsInDraft: 2)
        XCTAssertEqual(published.name, "plan_published")
        XCTAssertEqual(published.properties, ["weeks": .count(12), "workouts": .count(46), "edits_in_draft": .count(2)])
        XCTAssertEqual(CoachV2Analytics.Event.planDraftDiscarded.name, "plan_draft_discarded")
        XCTAssertTrue(CoachV2Analytics.Event.planDraftDiscarded.properties.isEmpty)
    }

    // MARK: C8.7 summary / copy / errors

    func testPublishSummaryDiffAndCopy() {
        func w(_ date: String, _ type: String, _ km: Double) -> CoachPlanVersionWorkout {
            CoachPlanVersionWorkout(scheduledDate: date, type: type, distance: km, duration: nil, notes: nil,
                                    trainingPhase: nil)
        }
        let draft = [w("2026-12-10", "easy", 4), w("2026-12-11", "tempo", 5)]
        let live = [w("2026-12-10", "easy", 5), w("2026-12-12", "long", 12)]
        let rows = CoachPlanPublishSummaryBuilder.nextSevenDaysDiff(
            draft: draft, live: live, from: today, calendar: calendar)
        XCTAssertEqual(rows.map(\.dateISO), ["2026-12-10", "2026-12-11", "2026-12-12"])
        XCTAssertTrue(rows[0].line.contains("→"))
        XCTAssertEqual(CoachPlanDraftCopy.replaces(18), "Replaces 18 upcoming workouts.")
        XCTAssertEqual(CoachPlanDraftCopy.includingCoachSet(3), "Including 3 you set before.")
        XCTAssertTrue(CoachPlanDraftCopy.publishFailed(athlete: "Yoni").contains("Yoni"))
        XCTAssertTrue(CoachPlanDraftCopy.notesLabel().contains(RunSmartBrand.appName))
        XCTAssertFalse(CoachPlanDraftCopy.notesLabel().contains("RunSmart"))
        XCTAssertTrue(CoachPlanDraftCopy.athleteChangedReplaced(count: 2, athlete: "Yoni")
            .contains("changed will be replaced."))
        XCTAssertEqual(CoachPlanDraftCopy.offlineEdit, "Editing a draft needs a connection.")
        XCTAssertEqual(CoachPlanDraftCopy.offlinePublish, "Publishing needs a connection.")
    }

    func testPublishSummaryCountsCoachSetAndAthleteChanges() async {
        let service = MockCoachPlanDraftService()
        let id = UUID()
        service.storedVersion = CoachPlanVersion(
            id: id, athleteID: athleteID, status: "draft", origin: "ai", revision: 1, basePlanID: nil,
            startDateISO: "2026-12-10", totalWeeksValue: 2,
            workouts: [
                CoachPlanVersionWorkout(scheduledDate: "2026-12-10", type: "easy", distance: 4, duration: nil,
                                        notes: nil, trainingPhase: nil),
            ]
        )
        let live = [
            CoachPlanVersionWorkout(scheduledDate: "2026-12-10", type: "easy", distance: 5, duration: nil,
                                    notes: nil, trainingPhase: nil, source: "coach", athleteChange: nil),
            CoachPlanVersionWorkout(scheduledDate: "2026-12-11", type: "tempo", distance: 6, duration: nil,
                                    notes: nil, trainingPhase: nil, source: "ai", athleteChange: "moved"),
            CoachPlanVersionWorkout(scheduledDate: "2026-12-12", type: "easy", distance: 8, duration: nil,
                                    notes: nil, trainingPhase: nil, source: "ai", completed: true),
        ]
        let model = CoachPlanDraftReviewModel(
            versionID: id, athleteName: "Yoni", athleteID: athleteID, today: today, calendar: calendar,
            service: service, center: CoachPlanDraftCenter(service: service, tracker: SpyAnalytics()),
            loadLive: { live }
        )
        await model.load()
        let lines = model.publishSummaryLines
        XCTAssertTrue(lines.contains("Replaces 2 upcoming workouts."))
        XCTAssertTrue(lines.contains("Including 1 you set before."))
        XCTAssertTrue(lines.contains { $0.contains("changed will be replaced") })
        XCTAssertTrue(lines.contains(CoachPlanDraftCopy.completedStay))
    }

    func testStaleRevisionDisablesPublishUntilLoadLatest() async {
        let service = MockCoachPlanDraftService()
        let id = UUID()
        service.storedVersion = CoachPlanVersion(
            id: id, athleteID: athleteID, status: "draft", origin: "ai", revision: 1, basePlanID: nil,
            startDateISO: "2026-12-10", totalWeeksValue: 1,
            workouts: [
                CoachPlanVersionWorkout(scheduledDate: "2026-12-10", type: "easy", distance: 4, duration: nil,
                                        notes: nil, trainingPhase: nil),
            ]
        )
        service.publishResult = .failure(PostgrestError(code: "40001", message: "edit_conflict"))
        let model = CoachPlanDraftReviewModel(
            versionID: id, athleteName: "Yoni", athleteID: athleteID, today: today, calendar: calendar,
            service: service, center: CoachPlanDraftCenter(service: service, tracker: SpyAnalytics())
        )
        await model.load()
        XCTAssertTrue(model.canPublish)
        let published = await model.publish()
        XCTAssertFalse(published)
        XCTAssertTrue(model.staleRevision)
        XCTAssertFalse(model.canPublish)
        XCTAssertEqual(model.publishError, CoachPlanDraftCopy.staleRevision)
        service.publishResult = .success(
            CoachPlanPublishResult(versionID: id, revision: 2, planID: nil, written: 1, replaced: 0,
                                   replacedAthleteChanged: 0, replacedCoachSet: 0, skippedCompleted: 0,
                                   keptCompleted: 0, fromDate: nil, pushQueued: true)
        )
        await model.loadLatest()
        XCTAssertFalse(model.staleRevision)
        XCTAssertNil(model.publishError)
        XCTAssertTrue(model.canPublish)
    }

    func testPublishFailureMapping() {
        XCTAssertEqual(CoachPlanPublishFailure.map(URLError(.notConnectedToInternet)), .offline)
        struct Fake: Error {}
        XCTAssertEqual(CoachPlanPublishFailure.staleRevision.copy(athlete: "Yoni"),
                       CoachPlanDraftCopy.staleRevision)
        XCTAssertEqual(CoachPlanPublishFailure.linkGone.copy(athlete: "Yoni"),
                       CoachPlanDraftCopy.linkGone(athlete: "Yoni"))
        XCTAssertEqual(CoachPlanPublishFailure.empty.copy(athlete: "Yoni"), CoachPlanDraftCopy.emptyPublish)
    }

    func testYourChangeMarkerAndOfflineGate() async {
        let service = MockCoachPlanDraftService()
        let id = UUID()
        service.storedVersion = CoachPlanVersion(
            id: id, athleteID: athleteID, status: "draft", origin: "ai", revision: 1, basePlanID: nil,
            startDateISO: "2026-12-10", totalWeeksValue: 4,
            workouts: [
                CoachPlanVersionWorkout(scheduledDate: "2026-12-10", type: "easy", distance: 5, duration: nil,
                                        notes: nil, trainingPhase: "base", coachChanged: false),
            ]
        )
        let model = CoachPlanDraftReviewModel(versionID: id, athleteName: "Yoni", athleteID: athleteID,
                                              today: today, calendar: calendar, service: service,
                                              center: CoachPlanDraftCenter(service: service, tracker: SpyAnalytics()))
        await model.load()
        XCTAssertTrue(model.canPublish)
        model.isOnline = false
        XCTAssertFalse(model.canPublish)
        XCTAssertEqual(model.offlineNotice, CoachPlanDraftCopy.offlineEdit)
        model.isOnline = true
        await model.saveDay(CoachPlanDraftWorkoutUpdate(scheduledDate: "2026-12-10", type: "tempo", distance: 7))
        XCTAssertEqual(model.editsInDraft, 1)
        XCTAssertEqual(service.updates.count, 1)
        XCTAssertTrue(model.version?.workouts.first?.coachChanged == true)
    }

    func testCloneVersionsAndDiscardAnalytics() async throws {
        let service = MockCoachPlanDraftService()
        let spy = SpyAnalytics()
        let center = CoachPlanDraftCenter(service: service, tracker: spy)
        let draftID = UUID()
        service.cloneResult = .success(CoachPlanCloneResult(versionID: draftID, revision: 1, workouts: 3))
        let cloned = try await service.cloneLivePlan(athleteID: athleteID)
        XCTAssertEqual(cloned.versionID, draftID)
        XCTAssertEqual(service.clonedAthletes, [athleteID])

        service.listedVersions = [
            CoachPlanListedVersion(id: UUID(), status: "published", origin: "ai", revision: 2,
                                   publishedAt: "2026-11-22T18:00:00Z", title: "10K", totalWeeks: 12, live: true),
            CoachPlanListedVersion(id: UUID(), status: "archived", origin: "coach", revision: 1,
                                   publishedAt: "2026-11-08T10:00:00Z", title: "10K", totalWeeks: 12, live: false),
        ]
        let versions = CoachPlanVersionsModel(athleteID: athleteID, athleteName: "Yoni", calendar: calendar,
                                              service: service)
        await versions.load()
        XCTAssertEqual(versions.rows.count, 2)
        XCTAssertTrue(versions.line(for: versions.rows[0]).contains("live"))
        XCTAssertTrue(versions.line(for: versions.rows[1]).contains("replaced"))

        service.storedVersion = CoachPlanVersion(
            id: draftID, athleteID: athleteID, status: "draft", origin: "coach", revision: 1, basePlanID: nil,
            startDateISO: "2026-12-10", totalWeeksValue: 2, workouts: [
                CoachPlanVersionWorkout(scheduledDate: "2026-12-10", type: "easy", distance: 4, duration: nil,
                                        notes: nil, trainingPhase: nil, coachChanged: true),
            ])
        let review = CoachPlanDraftReviewModel(versionID: draftID, athleteName: "Yoni", athleteID: athleteID,
                                               today: today, calendar: calendar, service: service, center: center,
                                               tracker: spy)
        await review.load()
        let published = await review.publish()
        XCTAssertTrue(published)
        XCTAssertTrue(spy.events.contains { $0.name == "plan_published" })

        service.storedVersion = CoachPlanVersion(
            id: draftID, athleteID: athleteID, status: "draft", origin: "coach", revision: 1, basePlanID: nil,
            startDateISO: "2026-12-10", totalWeeksValue: 2, workouts: service.storedVersion?.workouts ?? [])
        let discardReview = CoachPlanDraftReviewModel(versionID: draftID, athleteName: "Yoni", athleteID: athleteID,
                                                      today: today, calendar: calendar, service: service,
                                                      center: center, tracker: spy)
        await discardReview.load()
        let discarded = await discardReview.discard()
        XCTAssertTrue(discarded)
        XCTAssertEqual(service.discarded, [draftID])
        XCTAssertTrue(spy.events.contains { $0.name == "plan_draft_discarded" })
    }

    // MARK: INV-5

    /// The athlete's client reads plan data only from `plans` and `workouts`. Draft versions are named
    /// only in Coach* files (the coach's screens and services).
    func testOnlyCoachFilesReferenceDraftVersions() throws {
        let appFolder = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("IOS RunSmart app")
        let markers = ["coach_plan_version", "coach_get_plan_version", "coach_get_open_draft",
                       "coach_save_ai_plan_draft", "coach_publish_plan_version", "coach_clone_live_plan",
                       "coach_update_draft_workout", "coach_list_plan_versions",
                       "CoachPlanVersion", "CoachPlanDraftService", "CoachPlanDraftRPC", "CoachPlanReview"]
        let files = try XCTUnwrap(FileManager.default.enumerator(at: appFolder, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" }
        XCTAssertGreaterThan(files.count, 100, "the app sources were found")
        var offenders: [String] = []
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            if markers.contains(where: text.contains), !file.lastPathComponent.hasPrefix("Coach") {
                offenders.append(file.lastPathComponent)
            }
        }
        XCTAssertEqual(offenders, [], "draft versions must stay out of athlete code paths")
    }
}
