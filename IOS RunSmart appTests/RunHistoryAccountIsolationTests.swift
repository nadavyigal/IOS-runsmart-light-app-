import XCTest
@testable import IOS_RunSmart_app

/// TestFlight 1.3.1 (57): run history was stored once for the whole phone, so a second account
/// signed in on the same iPhone saw the first account's runs. History is now kept per account.
final class RunHistoryAccountIsolationTests: XCTestCase {
    private let accountA = "AAAAAAAA-0000-0000-0000-000000000001"
    private let accountB = "BBBBBBBB-0000-0000-0000-000000000002"
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var signedIn: String?
    private var store: RunSmartLocalStore!

    override func setUp() {
        super.setUp()
        suiteName = "RunHistoryAccountIsolationTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        signedIn = nil
        store = RunSmartLocalStore(defaults: defaults, accountID: { [unowned self] in self.signedIn })
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        store = nil
        super.tearDown()
    }

    func testAccountBDoesNotSeeAccountARunsAndASeesThemAgainAfterSwitchingBack() {
        signedIn = accountA
        let run = makeRun()
        store.saveRun(run)
        XCTAssertEqual(store.loadRuns().map(\.id), [run.id])

        signedIn = accountB
        XCTAssertTrue(store.loadRuns().isEmpty)

        signedIn = accountA
        XCTAssertEqual(store.loadRuns().map(\.id), [run.id])
    }

    func testSignedOutDoesNotSeeTheLastAccountsRuns() {
        signedIn = accountA
        store.saveRun(makeRun())

        signedIn = nil
        XCTAssertTrue(store.loadRuns().isEmpty)
    }

    func testUnsyncedRunSurvivesSignOutAndAnotherAccount() {
        signedIn = accountA
        var run = makeRun()
        run.syncedAt = nil
        store.saveRun(run)

        signedIn = nil
        signedIn = accountB
        store.saveRun(makeRun())

        signedIn = accountA
        let restored = store.loadRuns()
        XCTAssertEqual(restored.map(\.id), [run.id])
        XCTAssertNil(restored.first?.syncedAt)
    }

    func testHiddenRunsReportsAndRoutesAreKeptPerAccount() {
        signedIn = accountA
        var garminRun = makeRun()
        garminRun.providerActivityID = "garmin-1"
        garminRun.source = .garmin
        store.saveRun(garminRun)
        store.removeRun(garminRun)
        XCTAssertTrue(store.isRunHidden(garminRun))
        let route = makeRoute()
        store.saveSavedRoute(route)

        signedIn = accountB
        XCTAssertFalse(store.isRunHidden(garminRun), "B's own copy of this activity must not be hidden by A")
        XCTAssertTrue(store.loadSavedRoutes().isEmpty)
        XCTAssertTrue(store.loadRunReports().isEmpty)

        signedIn = accountA
        XCTAssertTrue(store.isRunHidden(garminRun))
        XCTAssertEqual(store.loadSavedRoutes().map(\.id), [route.id])
    }

    func testAccountIDCaseDoesNotSplitHistory() {
        signedIn = accountA
        let run = makeRun()
        store.saveRun(run)

        signedIn = accountA.lowercased()
        XCTAssertEqual(store.loadRuns().map(\.id), [run.id])
    }

    // MARK: - History saved by 1.3.1 and earlier

    func testLegacyHistoryGoesToTheAccountSignedInAtUpdate() throws {
        let run = makeRun()
        try writeLegacyRuns([run])

        XCTAssertTrue(store.migrateLegacyHistory(ownerID: accountA))
        XCTAssertNil(defaults.data(forKey: "runsmart.runs"))

        signedIn = accountA
        XCTAssertEqual(store.loadRuns().map(\.id), [run.id])
        signedIn = accountB
        XCTAssertTrue(store.loadRuns().isEmpty)
    }

    func testLegacyHistoryWithNoOwnerIsSetAsideAndNobodySeesIt() throws {
        let run = makeRun()
        try writeLegacyRuns([run])

        XCTAssertTrue(store.migrateLegacyHistory(ownerID: nil))
        XCTAssertNil(defaults.data(forKey: "runsmart.runs"))
        XCTAssertNotNil(defaults.data(forKey: RunSmartLocalStore.unassignedKeyPrefix + "runs"),
                        "Rows are kept aside, not deleted")

        for account in [accountA, accountB, nil] {
            signedIn = account
            XCTAssertTrue(store.loadRuns().isEmpty)
        }
        // A later sign-in with a known owner cannot claim rows already set aside.
        XCTAssertFalse(store.migrateLegacyHistory(ownerID: accountB))
        signedIn = accountB
        XCTAssertTrue(store.loadRuns().isEmpty)
    }

    func testLegacyMigrationNeverOverwritesAnAccountsCurrentHistory() throws {
        signedIn = accountA
        let current = makeRun()
        store.saveRun(current)
        let legacy = makeRun()
        try writeLegacyRuns([legacy])

        XCTAssertTrue(store.migrateLegacyHistory(ownerID: accountA))
        XCTAssertEqual(store.loadRuns().map(\.id), [current.id])
        XCTAssertNotNil(defaults.data(forKey: RunSmartLocalStore.unassignedKeyPrefix + "runs"))
    }

    func testDeletingAnAccountClearsOnlyThatAccountsHistory() {
        signedIn = accountA
        store.saveRun(makeRun())
        signedIn = accountB
        let bRun = makeRun()
        store.saveRun(bRun)

        signedIn = nil
        store.clearUserData(accountID: accountA)

        signedIn = accountA
        XCTAssertTrue(store.loadRuns().isEmpty)
        signedIn = accountB
        XCTAssertEqual(store.loadRuns().map(\.id), [bRun.id])
    }

    func testOperationStartedByAKeepsWritingToAAfterBSignsInDuringAnAwait() async {
        signedIn = accountA
        let run = makeRun()

        await store.withAccountPinned {
            await Task.yield() // the network call
            signedIn = accountB // B signs in while A's operation is suspended
            store.saveRun(run)
            XCTAssertEqual(store.loadRuns().map(\.id), [run.id], "Reads inside the operation stay on A")
        }

        XCTAssertTrue(store.loadRuns().isEmpty, "B never gets A's run")
        signedIn = accountA
        XCTAssertEqual(store.loadRuns().map(\.id), [run.id])
    }

    func testOperationPinnedWhileSignedOutDoesNotWriteIntoTheNextAccount() async {
        signedIn = nil
        await store.withAccountPinned {
            await Task.yield()
            signedIn = accountB
            store.saveSavedRoute(makeRoute())
        }
        XCTAssertTrue(store.loadSavedRoutes().isEmpty)
    }

    func testDeletingAnAccountKeepsAnotherAccountsHealthAnchor() {
        let keyA = HealthKitAnchoredImport.accountKey(for: UUID(uuidString: accountA))
        let keyB = HealthKitAnchoredImport.accountKey(for: UUID(uuidString: accountB))
        store.setWorkoutAnchorData(Data([1]), accountKey: keyA)
        store.setWorkoutAnchorData(Data([2]), accountKey: keyB)

        store.clearUserData(accountID: accountA)

        XCTAssertNil(store.workoutAnchorData(accountKey: keyA))
        XCTAssertEqual(store.workoutAnchorData(accountKey: keyB), Data([2]),
                       "B's next Health sync must not replay all history")
    }

    // MARK: - Helpers

    private func writeLegacyRuns(_ runs: [RecordedRun]) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        defaults.set(try encoder.encode(runs), forKey: "runsmart.runs")
    }

    private func makeRun() -> RecordedRun {
        let start = Date(timeIntervalSince1970: 1_765_000_000 + Double.random(in: 0...1_000_000).rounded())
        return RecordedRun(
            id: UUID(),
            providerActivityID: nil,
            source: .runSmart,
            startedAt: start,
            endedAt: start.addingTimeInterval(1_800),
            distanceMeters: 5_000,
            movingTimeSeconds: 1_800,
            averagePaceSecondsPerKm: 360,
            averageHeartRateBPM: nil,
            routePoints: [],
            syncedAt: Date(timeIntervalSince1970: 1_765_000_000)
        )
    }

    private func makeRoute() -> SavedRoute {
        let now = Date(timeIntervalSince1970: 1_765_000_000)
        return SavedRoute(
            id: UUID(),
            name: "Park loop",
            distanceMeters: 1_100,
            elevationGainMeters: 5,
            points: [],
            source: .recorded,
            tags: [],
            notes: "",
            isFavorite: false,
            createdAt: now,
            updatedAt: now
        )
    }
}
