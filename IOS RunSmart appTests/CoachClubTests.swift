import Supabase
import XCTest
@testable import IOS_RunSmart_app

/// C8.14 clubs: rules, roster filter, and join consent copy.
@MainActor
final class CoachClubTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private var today: Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: 16))!
    }

    func testCanSaveNeedsANameAndALegalGroupDate() {
        let legal = GroupPlanRules.suggestedDefault(today: today, calendar: calendar)
        let individual = CoachClubDraft(name: "Tuesday crew", mode: .individual, settings: legal)
        XCTAssertTrue(CoachClubRules.canSave(individual, today: today, calendar: calendar))
        XCTAssertFalse(CoachClubRules.canSave(
            CoachClubDraft(name: "   ", mode: .individual, settings: legal), today: today, calendar: calendar
        ))

        var group = CoachClubDraft(name: "Tuesday crew", mode: .group, settings: legal)
        XCTAssertTrue(CoachClubRules.canSave(group, today: today, calendar: calendar))
        group.settings.raceDate = calendar.date(byAdding: .day, value: -1, to: today)!
        XCTAssertFalse(CoachClubRules.canSave(group, today: today, calendar: calendar))
        group.settings.raceDate = calendar.date(byAdding: .day, value: 10, to: today)!
        XCTAssertFalse(CoachClubRules.canSave(group, today: today, calendar: calendar))
    }

    func testNameValidationMatchesServer() {
        XCTAssertFalse(CoachClubRules.isValidName(""))
        XCTAssertFalse(CoachClubRules.isValidName("   "))
        XCTAssertTrue(CoachClubRules.isValidName("Tuesday crew"))
        XCTAssertEqual(CoachClubRules.trimmedName("  Crew  "), "Crew")
        XCTAssertFalse(CoachClubRules.isValidName(String(repeating: "x", count: 61)))
    }

    func testJoinerConfirmWhenModeOrSettingsChange() {
        let race = calendar.date(byAdding: .day, value: 70, to: today)!
        let original = CoachClub(
            id: UUID(), name: "My club", mode: .group,
            settings: GroupPlanSettings(goal: "habit", targetDistance: "5k", raceDate: race, level: "beginner", runsPerWeek: 3)
        )
        var draft = CoachClubDraft(club: original)
        XCTAssertFalse(CoachClubRules.needsJoinerConfirm(original: original, draft: draft, calendar: calendar))

        draft.name = "Renamed"
        XCTAssertFalse(CoachClubRules.needsJoinerConfirm(original: original, draft: draft, calendar: calendar))

        draft.mode = .individual
        XCTAssertTrue(CoachClubRules.needsJoinerConfirm(original: original, draft: draft, calendar: calendar))

        draft = CoachClubDraft(club: original)
        draft.settings.runsPerWeek = 4
        XCTAssertTrue(CoachClubRules.needsJoinerConfirm(original: original, draft: draft, calendar: calendar))
    }

    func testDeleteBlockedWhileMembersRemain() {
        XCTAssertTrue(CoachClubRules.canDelete(memberCount: 0))
        XCTAssertFalse(CoachClubRules.canDelete(memberCount: 1))
        XCTAssertEqual(CoachClubCopy.deleteBlocked, "Move or remove its athletes first")
        XCTAssertEqual(CoachClubCopy.joinerConfirm,
                         "This applies to athletes who join from now on. Current athletes keep their plans.")
    }

    func testRosterFilterKeepsOnlySelectedClub() {
        let a = UUID(), b = UUID(), clubA = UUID(), clubB = UUID()
        let linkedAt = today
        let summary = { (id: UUID, name: String) in
            CoachAthleteSummary(athleteID: id, displayName: name, linkedAt: linkedAt, hasActivePlan: true)
        }
        let rows = [
            CoachAthleteRow(athlete: summary(a, "A"), status: .onTrack, done: 1, planned: 1, missed: 0, lastRun: nil),
            CoachAthleteRow(athlete: summary(b, "B"), status: .onTrack, done: 1, planned: 1, missed: 0, lastRun: nil),
        ]
        let clubs = [
            CoachClub(id: clubA, name: "A", mode: .individual, settings: nil),
            CoachClub(id: clubB, name: "B", mode: .individual, settings: nil),
        ]
        let filtered = CoachClubFilter.rows(rows, club: clubA, clubs: clubs, memberships: [a: clubA, b: clubB])
        XCTAssertEqual(filtered.map(\.id), [a])
        XCTAssertEqual(CoachClubFilter.rows(rows, club: nil, clubs: clubs, memberships: [a: clubA, b: clubB]).count, 2)
    }

    func testAthleteGateUsesClubsWhenAvailable() async {
        let bare = CoachPlanSetupModel(repository: StubCoachPlanRepo(mode: nil))
        let clubs = CoachClubsModel()
        XCTAssertEqual(CoachAthleteGate.surface(clubs: clubs, setup: bare), .loading)
        XCTAssertFalse(CoachAthleteGate.showsRoster(clubs: clubs, setup: bare))

        let club = CoachClub(id: UUID(), name: "Crew", mode: .individual, settings: nil)
        clubs.loadPreview(clubs: [club], memberships: [:])
        XCTAssertTrue(CoachAthleteGate.showsRoster(clubs: clubs, setup: bare))
        XCTAssertEqual(CoachAthleteGate.surface(clubs: clubs, setup: bare), .roster)
        XCTAssertTrue(CoachAthleteGate.navigationReady(clubs: clubs, setup: bare))

        let ready = CoachPlanSetupModel(repository: StubCoachPlanRepo(mode: .individual))
        await ready.load()
        XCTAssertTrue(ready.showsInvite)
        clubs.loadPreview(clubs: [], memberships: [:])
        XCTAssertFalse(CoachAthleteGate.showsRoster(clubs: clubs, setup: ready))
        XCTAssertEqual(CoachAthleteGate.surface(clubs: clubs, setup: ready), .setupPrompt)

        clubs.loadPreviewUnavailable()
        XCTAssertTrue(CoachAthleteGate.showsRoster(clubs: clubs, setup: ready))
        XCTAssertEqual(CoachAthleteGate.surface(clubs: clubs, setup: ready), .roster)

        await bare.load()
        clubs.loadPreviewUnavailable()
        XCTAssertFalse(bare.showsInvite)
        XCTAssertEqual(CoachAthleteGate.surface(clubs: clubs, setup: bare), .setupPrompt)

        clubs.loadPreviewFailed()
        XCTAssertEqual(CoachAthleteGate.surface(clubs: clubs, setup: bare), .clubsFailed)
        XCTAssertFalse(CoachAthleteGate.showsRoster(clubs: clubs, setup: bare))
        clubs.loadPreviewFailed()
        XCTAssertEqual(CoachAthleteGate.surface(clubs: clubs, setup: ready), .roster)
    }

    func testMissingColumnCountsAsClubsUnavailable() {
        XCTAssertTrue(CoachClubAvailability.isMissing(PostgrestError(
            code: "PGRST204",
            message: "Could not find the 'plan_mode' column of 'coach_groups' in the schema cache"
        )))
        XCTAssertTrue(CoachClubAvailability.isMissing(PostgrestError(
            code: "42703",
            message: "column \"plan_mode\" of relation \"coach_groups\" does not exist"
        )))
        XCTAssertTrue(CoachClubAvailability.isMissing(PostgrestError(
            message: "column coach_groups.group_settings does not exist"
        )))
        XCTAssertFalse(CoachClubAvailability.isMissing(PostgrestError(
            code: "42501",
            message: "permission denied for table coach_groups"
        )))
    }

    func testConsentGroupTitle() {
        XCTAssertEqual(
            CoachConsentCopy.groupTitle(coach: "Dana", group: "Tuesday crew"),
            "Join \(BidiText.isolate("Dana"))'s \(BidiText.isolate("Tuesday crew")) group"
        )
    }
}

private final class StubCoachPlanRepo: CoachPlanRepository, @unchecked Sendable {
    var setup: CoachPlanSetup
    init(mode: CoachPlanMode?) { setup = CoachPlanSetup(mode: mode, groupPlan: nil) }
    func loadPlanSetup() async throws -> CoachPlanSetup { setup }
    func setPlanMode(_ mode: CoachPlanMode) async throws { setup.mode = mode }
    func saveGroupPlan(_ settings: GroupPlanSettings) async throws { setup.groupPlan = settings }
}