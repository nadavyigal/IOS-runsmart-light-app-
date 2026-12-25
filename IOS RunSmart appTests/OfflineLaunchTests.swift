import XCTest
import Supabase
@testable import IOS_RunSmart_app

/// F01: with no connection a signed-in runner was sent back to the first setup question.
/// The app now opens from what this phone saved for that account, and setup shows only when
/// the server says it was never finished.
@MainActor
final class OfflineLaunchTests: XCTestCase {
    private let accountA = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000001")!
    private let accountB = UUID(uuidString: "BBBBBBBB-0000-0000-0000-000000000002")!

    /// The server and the stored login, as the test wants them to answer.
    @MainActor
    private final class FakeBackend {
        var signedIn: UUID?
        var restore: () async throws -> UUID = { throw URLError(.notConnectedToInternet) }
        var profile: (UUID) async throws -> DBProfile? = { _ in throw URLError(.notConnectedToInternet) }
        var offlineChanges: [Bool] = []
        var reconnects = 0
        nonisolated deinit {}
    }

    private var suiteName = ""
    private var defaults: UserDefaults!
    private var fake: FakeBackend!
    private var store: RunSmartLocalStore!

    override func setUp() async throws {
        suiteName = "OfflineLaunchTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        let fake = FakeBackend()
        self.fake = fake
        store = RunSmartLocalStore(defaults: defaults, accountID: { fake.signedIn?.uuidString })
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        store = nil
        fake = nil
    }

    private func makeSession(
        openAfter: Duration = .milliseconds(40), giveUpAfter: Duration = .milliseconds(120), retry: Duration = .milliseconds(20)
    ) -> SupabaseSession {
        let fake = self.fake!
        return SupabaseSession(backend: SessionBackend(
            storedUserID: { fake.signedIn },
            restore: { try await fake.restore() },
            fetchProfile: { try await fake.profile($0) },
            offlineChanged: { fake.offlineChanges.append($0) },
            reconnected: { fake.reconnects += 1 },
            openDelay: openAfter, giveUpDelay: giveUpAfter, retryDelay: { _ in retry }
        ), store: store)
    }

    private func waitUntil(_ what: String, file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool) async {
        for _ in 0..<400 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        XCTFail("Timed out: \(what)", file: file, line: line)
    }

    private func savedSetup(name: String = "Maya") -> OnboardingProfile {
        var profile = OnboardingProfile.empty
        profile.displayName = name
        profile.goal = "First 5K"
        return profile
    }

    private func row(name: String = "Maya", complete: Bool = true) throws -> DBProfile {
        try JSONDecoder().decode(DBProfile.self, from: Data("""
        {"id":"\(accountA.uuidString)","auth_user_id":"\(accountA.uuidString)","email":"","name":"\(name)",
         "goal":"First 5K","experience":"beginner","preferred_times":["Mon"],"days_per_week":3,
         "onboarding_complete":\(complete)}
        """.utf8))
    }

    private func hang() async throws -> Never {
        try await Task.sleep(for: .seconds(60))
        throw URLError(.timedOut)
    }

    // MARK: - Launch

    func testNoConnectionOpensTheAppFromTheSavedSetup() async {
        fake.signedIn = accountA
        fake.restore = { [accountA] in accountA }
        store.saveFinishedSetup(savedSetup(), for: accountA)
        let session = makeSession(openAfter: .seconds(30), giveUpAfter: .seconds(60))
        var seen: [SessionScreen] = []
        let watch = session.objectWillChange.sink { Task { @MainActor in seen.append(session.screen) } }
        session.connect()
        await waitUntil("opened from saved setup") { session.screen == .main }
        XCTAssertTrue(session.isOffline)
        XCTAssertTrue(session.openedOffline)
        XCTAssertEqual(session.onboardingProfile.goal, "First 5K")
        XCTAssertEqual(session.displayName, "Maya")
        XCTAssertEqual(fake.offlineChanges, [true])
        XCTAssertFalse(seen.contains(.onboarding), "Setup must never show")
        watch.cancel()
        session.stopConnecting()
    }

    func testWeakSignalOpensFromTheSavedSetupWithoutWaitingForTheServer() async {
        fake.signedIn = accountA
        fake.restore = { [unowned self] in try await self.hang() }
        store.saveFinishedSetup(savedSetup(), for: accountA)
        let session = makeSession()
        session.connect()
        XCTAssertEqual(session.screen, .launch)
        await waitUntil("opened after the short wait") { session.screen == .main }
        XCTAssertTrue(session.isOffline)
        session.stopConnecting()
    }

    func testNoSavedSetupShowsCantReachAndNeverSetup() async {
        fake.signedIn = accountA
        fake.restore = { [accountA] in accountA }
        let session = makeSession()
        session.connect()
        await waitUntil("asks for a connection") { session.needsConnection }
        XCTAssertEqual(session.screen, .needsConnection)
        XCTAssertFalse(session.isLoading)
        session.stopConnecting()
    }

    func testNoSavedSetupAndASilentServerShowsCantReachAfterTheLongWait() async {
        fake.signedIn = accountA
        fake.restore = { [unowned self] in try await self.hang() }
        let session = makeSession()
        session.connect()
        await waitUntil("asks for a connection") { session.screen == .needsConnection }
        session.stopConnecting()
    }

    func testReconnectClearsTheOfflineStateOnceAndKeepsTheProfileWhileRetrying() async throws {
        fake.signedIn = accountA
        fake.restore = { [accountA] in accountA }
        store.saveFinishedSetup(savedSetup(name: "Saved"), for: accountA)
        let session = makeSession()
        session.connect()
        await waitUntil("offline") { session.isOffline }
        session.setNotificationsEnabled(false)
        try await Task.sleep(for: .milliseconds(80)) // several failed retries
        XCTAssertFalse(session.onboardingProfile.notificationsEnabled, "A retry must not reset the profile in memory")
        XCTAssertEqual(fake.reconnects, 0)

        let fresh = try row(name: "Fresh")
        fake.profile = { _ in fresh }
        await waitUntil("back online") { !session.isOffline }
        XCTAssertEqual(session.screen, .main)
        XCTAssertEqual(session.displayName, "Fresh")
        XCTAssertEqual(fake.reconnects, 1)
        XCTAssertEqual(fake.offlineChanges, [true, false])
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(fake.reconnects, 1, "The retry loop stops after success")
        session.setNotificationsEnabled(true)
    }

    func testRejectedLoginGoesToSignInAlsoAfterAnOfflineOpen() async {
        fake.signedIn = accountA
        store.saveFinishedSetup(savedSetup(), for: accountA)
        let session = makeSession()
        session.connect()
        await waitUntil("offline") { session.isOffline }
        fake.restore = { throw AuthError.sessionMissing }
        await waitUntil("sign-in") { session.screen == .signedOut }
        XCTAssertFalse(session.isOffline)
        XCTAssertFalse(session.needsConnection)
        XCTAssertEqual(session.onboardingProfile, .empty)
        XCTAssertNotNil(store.loadFinishedSetup(for: accountA), "Signing in again on this phone still opens offline")
    }

    func testNobodySignedInGoesStraightToSignIn() async {
        fake.restore = { throw AuthError.sessionMissing }
        let session = makeSession(openAfter: .seconds(30), giveUpAfter: .seconds(60))
        session.connect()
        await waitUntil("sign-in") { session.screen == .signedOut }
        XCTAssertFalse(session.openedOffline)
    }

    func testAnotherAccountNeverSeesTheFirstAccountsSetup() async {
        fake.signedIn = accountA
        store.saveFinishedSetup(savedSetup(name: "Maya"), for: accountA)
        let session = makeSession()
        session.connect()
        await waitUntil("A opened offline") { session.screen == .main }

        fake.signedIn = accountB
        session.connect()
        XCTAssertNotEqual(session.screen, .main)
        XCTAssertEqual(session.onboardingProfile, .empty)
        await waitUntil("B has nothing saved") { session.screen == .needsConnection }
        XCTAssertEqual(session.displayName, "")
        session.stopConnecting()
    }

    func testAFailedRetryDoesNotCloseSetup() async {
        fake.signedIn = accountA
        fake.restore = { [accountA] in accountA }
        fake.profile = { _ in nil }
        let session = makeSession()
        session.connect()
        await waitUntil("setup") { session.screen == .onboarding }
        fake.profile = { _ in throw URLError(.notConnectedToInternet) }
        session.connect()
        await waitUntil("offline during setup") { session.isOffline }
        XCTAssertEqual(session.screen, .onboarding)
        session.stopConnecting()
    }

    func testTryAgainKeepsTheCantReachScreenUntilTheServerAnswers() async throws {
        fake.signedIn = accountA
        let session = makeSession()
        session.connect()
        await waitUntil("asks for a connection") { session.needsConnection }
        let found = try row()
        fake.restore = { [accountA] in accountA }
        fake.profile = { _ in found }
        session.connect()
        XCTAssertEqual(session.screen, .needsConnection, "Never sign-in or setup in between")
        await waitUntil("open") { session.screen == .main }
        XCTAssertEqual(session.reconnectCount, 1)
        XCTAssertFalse(session.openedOffline)
    }

    func testServerConfirmedMissingSetupShowsSetupAndForgetsTheSavedOne() async throws {
        fake.signedIn = accountA
        fake.restore = { [accountA] in accountA }
        fake.profile = { _ in nil }
        store.saveFinishedSetup(savedSetup(), for: accountA)
        let session = makeSession(openAfter: .seconds(30), giveUpAfter: .seconds(60))
        session.connect()
        await waitUntil("setup") { session.screen == .onboarding }
        XCTAssertNil(store.loadFinishedSetup(for: accountA))
    }

    func testAFinishedProfileIsSavedForTheNextOfflineLaunch() async throws {
        fake.signedIn = accountA
        let found = try row(name: "Maya")
        fake.profile = { _ in found }
        let session = makeSession()
        let result = await session.loadProfile(userID: accountA)
        XCTAssertEqual(result, .found)
        XCTAssertEqual(store.loadFinishedSetup(for: accountA)?.displayName, "Maya")
        XCTAssertNil(store.loadFinishedSetup(for: accountB))

        let unfinished = try row(complete: false)
        fake.profile = { _ in unfinished }
        _ = await session.loadProfile(userID: accountA)
        XCTAssertNil(store.loadFinishedSetup(for: accountA))
    }

    func testAProfileThatArrivesAfterAnotherAccountSignedInIsIgnored() async throws {
        fake.signedIn = accountA
        let found = try row(name: "Maya")
        fake.profile = { [unowned self] _ in
            self.fake.signedIn = self.accountB
            return found
        }
        let session = makeSession()
        let result = await session.loadProfile(userID: accountA)
        XCTAssertEqual(result, .failed)
        XCTAssertEqual(session.displayName, "")
        XCTAssertFalse(session.hasCompletedOnboarding)
    }

    // MARK: - Account deletion must not mistake "no answer" for "account gone"

    func testAFailedProfileLoadAfterAnOfflineOpenIsNotAnAccountThatIsGone() async {
        fake.signedIn = accountA
        store.saveFinishedSetup(savedSetup(), for: accountA)
        let session = makeSession()
        session.connect()
        await waitUntil("offline") { session.isOffline }
        XCTAssertNil(session.profile)
        let gone = await session.confirmsAccountIsGone(ownerID: accountA)
        XCTAssertFalse(gone, "Local data would be wiped for an account that still exists")

        fake.profile = { _ in nil }
        let confirmed = await session.confirmsAccountIsGone(ownerID: accountA)
        XCTAssertTrue(confirmed)
        session.stopConnecting()
    }

    // MARK: - Rules

    func testRestoreFailuresAreSplitIntoRejectedAndUnreachable() {
        func api(_ status: Int) -> AuthError {
            .api(message: "", errorCode: .unknown, underlyingData: Data(),
                 underlyingResponse: HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: status,
                                                     httpVersion: nil, headerFields: nil)!)
        }
        XCTAssertEqual(SessionRestoreResult.failure(AuthError.sessionMissing), .rejected)
        for status in [400, 401, 403, 404, 422] { XCTAssertEqual(SessionRestoreResult.failure(api(status)), .rejected, "\(status)") }
        for status in [408, 429, 500, 502, 503] { XCTAssertEqual(SessionRestoreResult.failure(api(status)), .unreachable, "\(status)") }
        XCTAssertEqual(SessionRestoreResult.failure(URLError(.timedOut)), .unreachable)
        XCTAssertEqual(SessionRestoreResult.failure(CancellationError()), .unreachable)
    }

    func testSetupShowsOnlyWhenTheServerConfirmedItIsMissing() {
        func screen(loading: Bool = false, needs: Bool = false, auth: Bool = true, done: Bool = false, missing: Bool = false) -> SessionScreen {
            .resolve(isLoading: loading, needsConnection: needs, isAuthenticated: auth,
                     hasCompletedOnboarding: done, isSetupConfirmedMissing: missing)
        }
        XCTAssertEqual(screen(loading: true), .launch)
        XCTAssertEqual(screen(needs: true), .needsConnection)
        XCTAssertEqual(screen(auth: false), .signedOut)
        XCTAssertEqual(screen(), .launch, "Signed in, setup not known yet")
        XCTAssertEqual(screen(missing: true), .onboarding)
        XCTAssertEqual(screen(done: true), .main)
    }

    func testRetryWaitsGrowFromFiveToThirtySeconds() {
        XCTAssertEqual((0..<6).map(SessionBackend.liveRetryDelay), [.seconds(5), .seconds(10), .seconds(20), .seconds(30), .seconds(30), .seconds(30)])
    }

    func testCantReachScreenDoesNotCountAsTheFirstUsableFrame() {
        XCTAssertNil(ActivationFirstFrameScreen.resolved(
            isLaunchOverlayVisible: false, isLoading: false, isAuthenticated: true,
            hasCompletedOnboarding: false, needsConnection: true
        ))
    }

    func testOfflineOpenSendsItsOwnEvent() {
        let spy = EventSpy()
        let original = Analytics.shared
        Analytics.shared = spy
        defer { Analytics.shared = original }
        Analytics.trackLaunchOfflineOpened()
        XCTAssertEqual(spy.names, ["launch_offline_opened"])
    }

    private nonisolated final class EventSpy: AnalyticsTracking {
        private(set) var names: [String] = []
        func track(_ event: String, properties: [String: Any]) { names.append(event) }
        func identify(userId: String, traits: [String: Any]) {}
        func register(properties: [String: Any]) {}
        func reset() {}
    }

    // MARK: - Saved plan

    private func makePlan(id: UUID = UUID(), days: [String] = ["2026-12-24", "2026-12-26", "2026-12-31"]) throws -> ActivePlan {
        let decoder = JSONDecoder()
        let plan = try decoder.decode(DBPlan.self, from: Data("""
        {"id":"\(id.uuidString)","profile_id":"\(accountA.uuidString)","title":"First 5K","description":null,
         "start_date":"2026-12-21","end_date":"2027-02-14","total_weeks":8,"is_active":true,"plan_type":"basic"}
        """.utf8))
        let workouts = try days.map { day in
            try decoder.decode(DBWorkout.self, from: Data("""
            {"id":"\(UUID().uuidString)","plan_id":"\(id.uuidString)","week":1,"day":"Thu","type":"easy","distance":2.5,
             "completed":false,"scheduled_date":"\(day)","locked":true,"source":"coach","coach_edited":true}
            """.utf8))
        }
        return ActivePlan(plan: plan, workouts: workouts)
    }

    private func resolve(offline: Bool = false, fetched: ActivePlan?, presence: Bool?, requests: UnsafeMutablePointer<Int>? = nil) async -> ActivePlan? {
        await TrainingPlanRepository.planUsingSavedCopy(
            authUserID: accountA, isOffline: offline, store: store,
            fetch: { requests?.pointee += 1; return fetched },
            presence: { requests?.pointee += 1; return presence }
        )
    }

    func testSavedPlanIsUsedWhenTheServerDoesNotAnswerAndClearedWhenThePlanIsGone() async throws {
        fake.signedIn = accountA
        let plan = try makePlan()
        _ = await resolve(fetched: plan, presence: nil)

        let unknown = await resolve(fetched: nil, presence: nil)
        XCTAssertEqual(unknown?.plan.id, plan.plan.id)
        XCTAssertEqual(unknown?.workouts.map(\.scheduledDate), plan.workouts.map(\.scheduledDate))
        XCTAssertEqual(unknown?.workouts.first?.locked, true, "Coach locks survive the round trip")
        let present = await resolve(fetched: nil, presence: true)
        XCTAssertEqual(present?.plan.id, plan.plan.id)

        let gone = await resolve(fetched: nil, presence: false)
        XCTAssertNil(gone)
        let after = await resolve(fetched: nil, presence: nil)
        XCTAssertNil(after, "A plan the server confirmed is gone must not come back")
    }

    /// Saving a suggested run writes to the plan, so it needs the server's plan, not the saved copy.
    func testASuggestedRunIsSavedToTheServersPlanOnly() async throws {
        let server = try makePlan(), created = try makePlan()
        var askedForSavedCopy: [Bool] = []
        var creates = 0
        func plan(server: ActivePlan?, presence: Bool?) async -> UUID? {
            await TrainingPlanRepository.planForSuggestion(
                activePlan: { askedForSavedCopy.append($0); return server },
                presence: { presence },
                create: { creates += 1; return created }
            )?.plan.id
        }

        let found = await plan(server: server, presence: true)
        XCTAssertEqual(found, server.plan.id)
        let unknown = await plan(server: nil, presence: nil)
        XCTAssertNil(unknown, "no answer is not the same as no plan")
        let failedRead = await plan(server: nil, presence: true)
        XCTAssertNil(failedRead, "the plan exists but did not load: do not replace it")
        XCTAssertEqual(creates, 0)
        let none = await plan(server: nil, presence: false)
        XCTAssertEqual(none, created.plan.id)
        XCTAssertEqual(creates, 1)
        XCTAssertEqual(askedForSavedCopy, [false, false, false, false])
    }

    func testOfflineReturnsTheSavedPlanWithoutARequest() async throws {
        fake.signedIn = accountA
        let plan = try makePlan()
        _ = await resolve(fetched: plan, presence: nil)
        var requests = 0
        let offline = await resolve(offline: true, fetched: nil, presence: false, requests: &requests)
        XCTAssertEqual(offline?.plan.id, plan.plan.id)
        XCTAssertEqual(requests, 0)
    }

    func testSavedPlanBelongsToOneAccountAndGoesWithIt() async throws {
        fake.signedIn = accountA
        store.saveActivePlan(try makePlan(), for: accountA)
        XCTAssertNil(store.loadActivePlan(for: accountB))
        XCTAssertNotNil(store.loadActivePlan(for: accountA))
        store.saveFinishedSetup(savedSetup(), for: accountA)
        store.clearUserData(accountID: accountA.uuidString)
        XCTAssertNil(store.loadActivePlan(for: accountA))
        XCTAssertNil(store.loadFinishedSetup(for: accountA))
    }

    func testSavedWorkoutsAreCutToTheAskedDates() throws {
        let plan = try makePlan()
        store.saveActivePlan(plan, for: accountA)
        let from = try XCTUnwrap(ISO8601DateFormatter.shortDate.date(from: "2026-12-25"))
        let to = try XCTUnwrap(ISO8601DateFormatter.shortDate.date(from: "2026-12-31"))
        XCTAssertEqual(TrainingPlanRepository.savedWorkouts(planID: plan.plan.id, authUserID: accountA, from: from, to: to, store: store)
            .map(\.scheduledDate), ["2026-12-26", "2026-12-31"])
        XCTAssertTrue(TrainingPlanRepository.savedWorkouts(planID: UUID(), authUserID: accountA, from: from, to: to, store: store).isEmpty)
    }

    func testUnknownStreakIsNotShownAsZeroDays() {
        XCTAssertEqual(TrainingMetrics.streakText(days: nil), "--")
        XCTAssertEqual(TrainingMetrics.streakText(days: 0), "0 days")
        XCTAssertEqual(TrainingMetrics.streakText(days: 12), "12 days")
        XCTAssertNil(TrainingMetrics.streakDays(fromLabel: "--"))
    }
}
