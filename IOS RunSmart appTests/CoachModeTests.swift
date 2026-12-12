import XCTest
@testable import IOS_RunSmart_app

/// Story 1.2: the Coach tab exists only for flagged coaches; the invite is
/// short, case-insensitive and shareable. "Coach" is the human coach, not the AI coach.
@MainActor
final class CoachModeTests: XCTestCase {
    private final class StubRepository: CoachModeRepository, @unchecked Sendable {
        var hasProfile: Result<Bool, Error> = .success(false)
        var invite: Result<String, Error> = .success("K7M2QX")
        private(set) var inviteCalls = 0

        func hasCoachProfile(userID: UUID) async throws -> Bool { try hasProfile.get() }

        func myInviteCode() async throws -> String {
            inviteCalls += 1
            return try invite.get()
        }
    }

    private struct Offline: Error {}

    private let userA = UUID(uuidString: "AAAAAAAA-0000-4000-8000-00000000000A")!
    private let userB = UUID(uuidString: "BBBBBBBB-0000-4000-8000-00000000000B")!

    // MARK: Tab visibility

    func testFlagOffRejectsCoachTabAndJoinNavigation() {
        XCTAssertFalse(RunSmartTab.visibleTabs(isCoach: true, coachModeEnabled: false).contains(.coach))
        let router = AppRouter(coachModeEnabled: false)
        router.open(.joinCoach)
        XCTAssertNil(router.activeSheet)
        router.open(.account)
        XCTAssertEqual(router.activeSheet?.id, RunSmartSheet.secondary(.account).id)
    }

    func testInviteURLDoesNotOpenJoinOrFallThroughToAuth() {
        let router = AppRouter(coachModeEnabled: false)
        for rawURL in ["https://www.runsmart-ai.com/join/ABC234", "runsmart://join/ABC234"] {
            XCTAssertFalse(router.shouldHandleAuthCallback(URL(string: rawURL)!))
            XCTAssertNil(router.activeSheet)
        }
        XCTAssertTrue(router.shouldHandleAuthCallback(URL(string: "runsmart://auth/callback")!))
    }

    func testCoachTabIsHiddenForNonCoaches() {
        let tabs = RunSmartTab.visibleTabs(isCoach: false)
        XCTAssertFalse(tabs.contains(.coach))
        XCTAssertEqual(tabs, [.today, .plan, .run, .report, .profile],
                       "non-coaches must see exactly the existing five tabs, in the existing order")
    }

    func testCoachTabIsHiddenWhenCoachModeIsOff() {
        XCTAssertFalse(RunSmartTab.visibleTabs(isCoach: true, coachModeEnabled: false).contains(.coach))
    }

    // P4.1: every account has five tabs. Athletes replaces Plan only for a coach with no plan.
    func testCoachWithoutOwnPlanSeesAthletesWherePlanSits() {
        let tabs = RunSmartTab.visibleTabs(isCoach: true, coachHasOwnPlan: false, coachModeEnabled: true)
        XCTAssertEqual(tabs, [.today, .coach, .run, .report, .profile])
        XCTAssertEqual(RunSmartTab.coach.title, "Athletes")
    }

    func testCoachWithOwnPlanKeepsTheAthleteTabs() {
        let tabs = RunSmartTab.visibleTabs(isCoach: true, coachHasOwnPlan: true, coachModeEnabled: true)
        XCTAssertEqual(tabs, [.today, .plan, .run, .report, .profile],
                       "a coach who runs keeps Plan; athletes sit in its Athletes segment")
    }

    func testCoachedAthleteKeepsTheFiveTabs() {
        XCTAssertEqual(RunSmartTab.visibleTabs(isCoach: false, coachHasOwnPlan: true, coachModeEnabled: true),
                       [.today, .plan, .run, .report, .profile])
    }

    func testShowAthletesFollowsWhereTheListLives() {
        let router = AppRouter(coachModeEnabled: true)
        router.showAthletes()
        XCTAssertEqual(router.selectedTab, .coach)
        router.coachHasOwnPlan = true
        router.coachPlanSegment = .myPlan
        router.showAthletes()
        XCTAssertEqual(router.selectedTab, .plan)
        XCTAssertEqual(router.coachPlanSegment, .athletes)
    }

    func testPlanLinksOpenMyPlanEvenFromAthletes() {
        let router = AppRouter(coachModeEnabled: true)
        router.coachHasOwnPlan = true
        router.showAthletes()
        XCTAssertEqual(router.coachPlanSegment, .athletes)
        router.openRemotePush(.plan)
        XCTAssertEqual(router.selectedTab, .plan)
        XCTAssertEqual(router.coachPlanSegment, .myPlan)
    }

    /// Codex #287: Coach Today counts as open on Plan > Athletes too, so a coach with a plan gets the T6 prompt.
    func testCoachAthletesShowOnTheCoachTabAndOnPlanAthletes() {
        let router = AppRouter(coachModeEnabled: true)
        router.selectedTab = .coach
        XCTAssertTrue(router.showsCoachAthletes)
        router.selectedTab = .today
        XCTAssertFalse(router.showsCoachAthletes)

        router.coachHasOwnPlan = true
        router.showAthletes()
        XCTAssertTrue(router.showsCoachAthletes)
        router.coachPlanSegment = .myPlan
        XCTAssertFalse(router.showsCoachAthletes)

        // A stale Athletes segment means nothing once the coach has no plan: Plan is their own plan screen.
        router.coachPlanSegment = .athletes
        router.coachHasOwnPlan = false
        XCTAssertFalse(router.showsCoachAthletes)

        // P4.2: Coach Today on Today counts too, but only when it lives there.
        router.selectedTab = .today
        XCTAssertFalse(router.showsCoachAthletes)
        router.coachTodayOnToday = true
        XCTAssertTrue(router.showsCoachAthletes)
    }

    /// Codex #287: a pushed athlete waits until the plan lookup says where the list lives, then opens once.
    func testPushedAthleteWaitsForThePlanLookup() {
        let router = AppRouter(coachModeEnabled: true)
        let athlete = CoachAthleteDestination(athleteID: UUID(), name: "Yoni", focusDayISO: nil, coachV2: true)
        router.openRemotePush(.coachAthlete(id: athlete.athleteID, name: "Yoni", dayISO: nil))
        XCTAssertEqual(router.selectedTab, .coach)

        // Lookup still running: the Coach tab screen must not take it, it may be rebuilt under Plan.
        XCTAssertNil(router.takePendingCoachDestination())
        XCTAssertEqual(router.pendingCoachDestination, athlete)

        // Lookup found a plan: the list moved to Plan > Athletes, and that screen gets the athlete.
        router.coachHasOwnPlan = true
        router.showAthletes()
        router.coachPlanResolved = true
        XCTAssertEqual(router.selectedTab, .plan)
        XCTAssertEqual(router.takePendingCoachDestination(), athlete)
        XCTAssertNil(router.pendingCoachDestination)
        XCTAssertNil(router.takePendingCoachDestination())
    }

    /// Another account must not open the last account's pushed athlete or filter.
    func testAnotherAccountDropsThePendingPush() {
        let router = AppRouter(coachModeEnabled: true)
        router.coachPlanResolved = true
        router.pendingCoachDestination = CoachAthleteDestination(athleteID: UUID(), name: "Yoni", focusDayISO: nil, coachV2: true)
        router.pendingCoachTodayFilter = CoachTodayFilter(dayISO: "2026-11-23")
        router.resetCoachSession()
        XCTAssertFalse(router.coachPlanResolved)
        XCTAssertNil(router.pendingCoachDestination)
        XCTAssertNil(router.pendingCoachTodayFilter)
    }

    func testTabBarDefaultsToTheNonCoachTabs() {
        // A tab bar built without being told the role must never show the Coach tab.
        let bar = CustomTabBar(selectedTab: .constant(.today))
        XCTAssertFalse(bar.tabs.contains(.coach))
    }

    func testStoreStartsAsNonCoach() {
        XCTAssertFalse(CoachModeStore(repository: StubRepository()).isCoach)
    }

    // MARK: Role check

    func testUserWithoutCoachProfileNeverGetsTheTab() async {
        let repository = StubRepository()
        repository.hasProfile = .success(false)
        let store = CoachModeStore(repository: repository)

        await store.refresh(userID: userA)

        XCTAssertFalse(store.isCoach)
        XCTAssertFalse(RunSmartTab.visibleTabs(isCoach: store.isCoach, coachModeEnabled: true).contains(.coach))
    }

    func testUserWithCoachProfileGetsTheTab() async {
        let repository = StubRepository()
        repository.hasProfile = .success(true)
        let store = CoachModeStore(repository: repository)

        await store.refresh(userID: userA)

        XCTAssertTrue(store.isCoach)
        XCTAssertTrue(RunSmartTab.visibleTabs(isCoach: store.isCoach, coachModeEnabled: true).contains(.coach))
    }

    func testSigningOutRemovesTheTab() async {
        let repository = StubRepository()
        repository.hasProfile = .success(true)
        let store = CoachModeStore(repository: repository)
        await store.refresh(userID: userA)
        XCTAssertTrue(store.isCoach)

        await store.refresh(userID: nil)

        XCTAssertFalse(store.isCoach, "signing out must remove the tab")
    }

    func testSwitchingToANonCoachAccountRemovesTheTab() async {
        let repository = StubRepository()
        repository.hasProfile = .success(true)
        let store = CoachModeStore(repository: repository)
        await store.refresh(userID: userA)
        XCTAssertTrue(store.isCoach)

        repository.hasProfile = .success(false)
        await store.refresh(userID: userB)

        XCTAssertFalse(store.isCoach)
    }

    func testFailedCheckNeverGrantsTheTabToANewUser() async {
        let repository = StubRepository()
        repository.hasProfile = .failure(Offline())
        let store = CoachModeStore(repository: repository)

        await store.refresh(userID: userA)

        XCTAssertFalse(store.isCoach)
    }

    func testFailedCheckKeepsTheTabForTheSameCoach() async {
        let repository = StubRepository()
        repository.hasProfile = .success(true)
        let store = CoachModeStore(repository: repository)
        await store.refresh(userID: userA)

        repository.hasProfile = .failure(Offline())
        await store.refresh(userID: userA)

        XCTAssertTrue(store.isCoach, "a coach on a flaky connection should not lose the tab")
    }

    func testFailedCheckAfterSwitchingUsersDoesNotCarryTheOldRole() async {
        let repository = StubRepository()
        repository.hasProfile = .success(true)
        let store = CoachModeStore(repository: repository)
        await store.refresh(userID: userA)

        repository.hasProfile = .failure(Offline())
        await store.refresh(userID: userB)

        XCTAssertFalse(store.isCoach, "user B must not inherit user A's coach tab")
    }

    // MARK: Invite

    func testInviteLinkIsBaseJoinCode() {
        let invite = CoachInvite(code: "K7M2QX")
        let base = URL(string: "https://example.test")!

        XCTAssertEqual(invite.link(baseURL: base).absoluteString, "https://example.test/join/K7M2QX")
        XCTAssertEqual(invite.link().absoluteString, ExternalURLs.inviteBase.absoluteString + "/join/K7M2QX")
    }

    func testInviteCodeIsCaseInsensitiveByUppercasing() {
        XCTAssertEqual(CoachInvite(code: " k7m2qx\n").code, "K7M2QX")
        XCTAssertEqual(CoachInvite(code: "k7m2qx"), CoachInvite(code: "K7M2QX"))
        XCTAssertTrue(CoachInvite(code: "k7m2qx").link().absoluteString.hasSuffix("/join/K7M2QX"))
    }

    func testShareMessageMatchesTheSpec() {
        let invite = CoachInvite(code: "K7M2QX")
        let base = URL(string: "https://example.test")!

        XCTAssertEqual(
            invite.shareMessage(baseURL: base),
            "Join my group in CoachRunner: https://example.test/join/K7M2QX  Code: K7M2QX"
        )
    }

    func testInviteViewModelLoadsTheCode() async {
        let repository = StubRepository()
        let viewModel = CoachInviteViewModel(repository: repository)

        await viewModel.load()

        XCTAssertEqual(viewModel.state, .loaded(CoachInvite(code: "K7M2QX")))
    }

    func testInviteViewModelShowsErrorThenRetrySucceeds() async {
        let repository = StubRepository()
        repository.invite = .failure(Offline())
        let viewModel = CoachInviteViewModel(repository: repository)

        await viewModel.load()
        XCTAssertEqual(viewModel.state, .failed)

        repository.invite = .success("abc234")
        await viewModel.load()

        XCTAssertEqual(viewModel.state, .loaded(CoachInvite(code: "ABC234")))
        XCTAssertEqual(repository.inviteCalls, 2)
    }
}
