import XCTest
import CoreLocation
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

    private func startupStore() -> RunSmartLocalStore {
        RunSmartLocalStore(defaults: defaults, accountID: { [unowned self] in self.signedIn },
                           migrateOnStartup: true)
    }

    @MainActor
    func testColdLaunchRestoresOwnerBeforeClaimingLegacyHistory() async throws {
        let local = startupStore()
        let legacy = makeRun()
        try writeLegacyRuns([legacy])
        XCTAssertNil(signedIn)
        XCTAssertTrue(local.loadRuns().isEmpty)
        let owner = await local.restoreStartupHistory {
            await Task.yield()
            return UUID(uuidString: self.accountA)
        }
        signedIn = owner?.uuidString
        XCTAssertEqual(local.loadRuns().map(\.id), [legacy.id])
        XCTAssertNil(defaults.data(forKey: "runsmart.unassigned.runs"))
        XCTAssertNil(defaults.data(forKey: "runsmart.runs"))
        signedIn = accountB
        XCTAssertTrue(local.loadRuns().isEmpty)
    }

    @MainActor
    func testEarlyWriteDuringRestorationIncludesLegacyRuns() async throws {
        let local = startupStore()
        let legacy = makeRun()
        let newRun = makeRun()
        try writeLegacyRuns([legacy])
        _ = await local.restoreStartupHistory {
            self.signedIn = self.accountA
            local.saveRun(newRun)
            return UUID(uuidString: self.accountA)
        }
        XCTAssertEqual(Set(local.loadRuns().map(\.id)), [legacy.id, newRun.id])
        XCTAssertNil(defaults.data(forKey: "runsmart.unassigned.runs"))
    }

    @MainActor
    func testStoredOwnerSurvivesFailedOfflineRefresh() async throws {
        signedIn = accountA
        let local = startupStore()
        let legacy = makeRun()
        try writeLegacyRuns([legacy])
        _ = await local.restoreStartupHistory { self.signedIn = nil; return nil }
        signedIn = accountA
        XCTAssertEqual(local.loadRuns().map(\.id), [legacy.id])
    }

    @MainActor
    func testFreshSignInCannotClaimLegacyHistoryBeforeAuthEvent() async throws {
        let local = startupStore()
        try writeLegacyRuns([makeRun()])
        _ = await local.restoreStartupHistory { nil }
        XCTAssertNotNil(defaults.data(forKey: "runsmart.runs"))
        signedIn = accountB
        XCTAssertTrue(local.loadRuns().isEmpty)
        XCTAssertTrue(local.migrateLegacyHistory(ownerID: nil))
        XCTAssertNotNil(defaults.data(forKey: "runsmart.unassigned.runs"))
    }

    func testStalePinCannotClaimStartupHistoryForAnotherAccount() throws {
        let local = startupStore()
        let run = makeRun()
        try writeLegacyRuns([run])
        signedIn = accountA
        local.performPinned(to: accountB.lowercased()) {
            XCTAssertTrue(local.loadRuns().isEmpty)
        }
        XCTAssertNotNil(defaults.data(forKey: "runsmart.runs"))
        XCTAssertEqual(local.loadRuns().map(\.id), [run.id])
    }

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

    // MARK: - Weekly card (F02)

    private func makeSummary() -> WeeklyProgressSummary {
        WeeklyProgressSummary.fallback(runsCompleted: 1, totalDistanceKm: 5)
    }

    func testWeeklyCardIsNotShownToAnotherAccountWithTheSameTotals() {
        signedIn = accountA
        let signature = WeeklySummarySignature(isoWeekKey: "2026-W52", runs: [makeRun()])
        store.saveWeeklySummary(makeSummary(), signature: signature)
        XCTAssertEqual(store.loadWeeklySummary(signature: signature)?.headline, "1 run · 5.0 km")

        signedIn = accountB
        XCTAssertNil(store.loadWeeklySummary(signature: signature))
        signedIn = nil
        XCTAssertNil(store.loadWeeklySummary(signature: signature))
        signedIn = accountA
        XCTAssertNotNil(store.loadWeeklySummary(signature: signature))
    }

    func testWeeklyCardIsRebuiltAfterANewRunADistanceChangeOrANewWeek() {
        signedIn = accountA
        let run = makeRun()
        store.saveWeeklySummary(makeSummary(), signature: WeeklySummarySignature(isoWeekKey: "2026-W52", runs: [run]))

        XCTAssertNil(store.loadWeeklySummary(signature: WeeklySummarySignature(isoWeekKey: "2026-W52", runs: [run, makeRun()])))
        var longer = run
        longer.distanceMeters += 100
        XCTAssertNil(store.loadWeeklySummary(signature: WeeklySummarySignature(isoWeekKey: "2026-W52", runs: [longer])))
        XCTAssertNil(store.loadWeeklySummary(signature: WeeklySummarySignature(isoWeekKey: "2027-W01", runs: [run])))

        var sameToOneTenth = run
        sameToOneTenth.distanceMeters += 10
        XCTAssertNotNil(store.loadWeeklySummary(signature: WeeklySummarySignature(isoWeekKey: "2026-W52", runs: [sameToOneTenth])))
    }

    func testDeletingAnAccountRemovesItsWeeklyCard() {
        signedIn = accountA
        let signature = WeeklySummarySignature(isoWeekKey: "2026-W52", runs: [makeRun()])
        store.saveWeeklySummary(makeSummary(), signature: signature)
        store.clearUserData(accountID: accountA)
        XCTAssertNil(defaults.data(forKey: RunSmartLocalStore.scopedKey("runsmart.weeklySummary", scope: accountA.lowercased())))
    }

    func testSavingAWeeklyCardRemovesTheOldPhoneWideCards() {
        defaults.set(Data([1]), forKey: "runsmart.weekly_summary.2026-W50")
        defaults.set(Data([2]), forKey: "runsmart.weekly_summary.2026-W51")
        defaults.set(Data([3]), forKey: "runsmart.unrelated")
        signedIn = accountA
        store.saveWeeklySummary(makeSummary(), signature: WeeklySummarySignature(isoWeekKey: "2026-W52", runs: [makeRun()]))
        XCTAssertNil(defaults.data(forKey: "runsmart.weekly_summary.2026-W50"))
        XCTAssertNil(defaults.data(forKey: "runsmart.weekly_summary.2026-W51"))
        XCTAssertNotNil(defaults.data(forKey: "runsmart.unrelated"))
    }

    // MARK: - Remote identity and deleted accounts

    func testOperationOwnerCheckRejectsTheAccountThatSignedInMidOperation() async {
        signedIn = accountA
        let a = UUID(uuidString: accountA), b = UUID(uuidString: accountB)
        await store.withAccountPinned {
            XCTAssertTrue(store.operationBelongs(to: a))
            await switchToB()
            // The service's currentUserID and ownedSession() return nothing for B here,
            // so no upload, workout completion or debrief runs as B with A's data.
            XCTAssertFalse(store.operationBelongs(to: b))
            XCTAssertTrue(store.operationBelongs(to: a))
            XCTAssertFalse(store.pinnedAccountIsCurrent)
        }
        XCTAssertTrue(store.operationBelongs(to: b), "Outside an operation, the signed-in account owns it")
    }

    func testInFlightOperationCannotRecreateADeletedAccountsHistory() async {
        signedIn = accountA
        await store.withAccountPinned {
            await Task.yield() // report request in flight
            store.clearUserData(accountID: accountA)
            store.saveRunReport(makeReport())
            store.saveRun(makeRun())
        }
        for key in RunSmartLocalStore.accountScopedKeys {
            XCTAssertNil(defaults.object(forKey: RunSmartLocalStore.scopedKey(key, scope: accountA.lowercased())), key)
        }
    }

    func testDeletingOneAccountDoesNotBlockAnotherAccountsWrites() {
        store.clearUserData(accountID: accountA)
        signedIn = accountB
        let run = makeRun()
        store.saveRun(run)
        XCTAssertEqual(store.loadRuns().map(\.id), [run.id])
    }

    // MARK: - Device operations suspended across a session change

    private nonisolated func connected(_ provider: String) -> ConnectedDeviceStatus {
        ConnectedDeviceStatus(provider: provider, state: .connected, lastSuccessfulSync: nil,
                              permissions: [], message: "A connected")
    }

    private func switchToB() async {
        await Task.yield()
        signedIn = accountB
    }

    private func assertStatusOnlyForA(_ provider: String) {
        XCTAssertEqual(signedIn, accountB)
        XCTAssertEqual(store.loadDeviceStatuses().first { $0.provider == provider }?.state, .disconnected)
        signedIn = accountA
        XCTAssertEqual(store.loadDeviceStatuses().first { $0.provider == provider }, connected(provider))
    }

    func testGarminConnectKeepsStatusWithStartingAccount() async {
        signedIn = accountA
        var devices = ProductionRunSmartServices.DeviceOperations()
        devices.connectGarmin = {
            await self.switchToB()
            return self.connected("Garmin Connect")
        }
        _ = await ProductionRunSmartServices(store: store, devices: devices).connect(provider: "Garmin Connect")
        assertStatusOnlyForA("Garmin Connect")
    }

    func testGarminSyncKeepsRunReviewAndStatusWithStartingAccount() async {
        signedIn = accountA
        var run = makeRun()
        run.source = .garmin
        run.providerActivityID = "garmin-isolation"
        var devices = ProductionRunSmartServices.DeviceOperations()
        devices.syncGarmin = { [run] in
            await self.switchToB()
            return GarminSyncResult(status: self.connected("Garmin Connect"), runs: [run])
        }
        _ = await ProductionRunSmartServices(store: store, devices: devices).syncNow(provider: "Garmin Connect")
        XCTAssertTrue(store.loadRuns().isEmpty)
        XCTAssertNil(store.firstSyncReview(provider: .garmin))
        assertStatusOnlyForA("Garmin Connect")
        XCTAssertEqual(store.loadRuns().map(\.id), [run.id])
        XCTAssertNotNil(store.firstSyncReview(provider: .garmin))
    }

    func testHealthAccessKeepsPermissionResultWithStartingAccount() async {
        signedIn = accountA
        var devices = ProductionRunSmartServices.DeviceOperations()
        devices.requestAccess = {
            await self.switchToB()
            return self.connected("HealthKit")
        }
        _ = await ProductionRunSmartServices(store: store, devices: devices).requestHealthAccess()
        assertStatusOnlyForA("HealthKit")
    }

    func testHealthConnectKeepsImportOnPermissionRequestAccount() async {
        signedIn = accountA
        var devices = ProductionRunSmartServices.DeviceOperations()
        devices.requestAccess = {
            await self.switchToB()
            return self.connected("HealthKit")
        }
        devices.importHealth = { _ in
            HealthKitImportResult(status: self.connected("HealthKit"), runs: [], wellness: nil, skippedDuplicates: 0)
        }
        _ = await ProductionRunSmartServices(store: store, devices: devices).connect(provider: "HealthKit")
        XCTAssertNil(store.firstSyncReview(provider: .healthKit))
        assertStatusOnlyForA("HealthKit")
        XCTAssertNotNil(store.firstSyncReview(provider: .healthKit))
    }

    func testHealthSyncKeepsStagedRunReviewAndStatusWithStartingAccount() async {
        signedIn = accountA
        var run = makeRun()
        run.source = .healthKit
        var devices = ProductionRunSmartServices.DeviceOperations()
        devices.importHealth = { [run] local in
            await self.switchToB()
            local.stageHealthImport(run)
            return HealthKitImportResult(status: self.connected("HealthKit"), runs: [run], wellness: nil, skippedDuplicates: 0)
        }
        _ = await ProductionRunSmartServices(store: store, devices: devices).syncHealthData()
        XCTAssertTrue(store.loadRuns().isEmpty)
        XCTAssertNil(store.firstSyncReview(provider: .healthKit))
        assertStatusOnlyForA("HealthKit")
        XCTAssertEqual(store.loadRuns().map(\.id), [run.id])
        XCTAssertNotNil(store.firstSyncReview(provider: .healthKit))
    }

    @MainActor
    func testRecoveredRunStopsBeforeProcessingUnderAnotherAccount() async {
        signedIn = accountA
        let run = makeRun()
        store.saveRun(run)
        await RunTabView.processRecovery(store: store) {
            await self.switchToB()
        } process: {
            XCTFail("Processing would reinsert A's run under B")
        } upload: {
            XCTFail("B must not upload A's run")
        }.value
        XCTAssertEqual(signedIn, accountB)
        XCTAssertTrue(store.loadRuns().isEmpty)
        signedIn = accountA
        XCTAssertEqual(store.loadRuns().map(\.id), [run.id])
    }

    @MainActor
    func testRecoveryKeepsInFlightWritesWithAAndSkipsUploadForB() async {
        signedIn = accountA
        let run = makeRun()
        await RunTabView.processRecovery(store: store) {
            await Task.yield()
        } process: {
            await self.switchToB()
            self.store.saveRun(run)
        } upload: {
            XCTFail("B must not upload A's run")
        }.value
        XCTAssertEqual(signedIn, accountB)
        XCTAssertTrue(store.loadRuns().isEmpty)
        signedIn = accountA
        XCTAssertEqual(store.loadRuns().map(\.id), [run.id])
    }

    @MainActor
    func testFinishTasksSkipExportAndProcessingIfOwnerChangesBeforeTheyStart() async {
        signedIn = accountA
        let owner = store.currentAccountScope
        let export = store.taskWithAccountPinned(to: owner) {
            XCTFail("A's export must never start under B")
        }
        let processing = RunTabView.processFinishedRun(store: store, ownerScope: owner) {
            XCTFail("A's processing must never start under B")
            return self.finishOutcome()
        } publish: { _ in
            XCTFail("B must not see A's outcome")
        } retry: {
            XCTFail("B must not retry A's coach upload")
        }
        signedIn = accountB
        await export.value
        await processing.value
    }

    @MainActor
    func testFinishProcessingKeepsItsPinAndSkipsLateUIAndCoachRetry() async {
        signedIn = accountA
        let outcome = finishOutcome()
        await RunTabView.processFinishedRun(store: store, ownerScope: store.currentAccountScope) {
            await self.switchToB()
            self.store.saveRun(outcome.canonicalRun)
            return outcome
        } publish: { _ in
            XCTFail("B must not see A's outcome")
        } retry: {
            XCTFail("B must not retry A's coach upload")
        }.value

        XCTAssertTrue(store.loadRuns().isEmpty)
        signedIn = accountA
        XCTAssertEqual(store.loadRuns().map(\.id), [outcome.canonicalRun.id])
    }

    @MainActor
    func testFinishProcessingPublishesAndRetriesForItsOwner() async {
        signedIn = accountA
        let outcome = finishOutcome()
        var published: PostActivityOutcome?
        var didRetry = false
        await RunTabView.processFinishedRun(store: store, ownerScope: store.currentAccountScope) {
            await Task.yield()
            return outcome
        } publish: {
            published = $0
        } retry: {
            didRetry = self.store.pinnedAccountIsCurrent
        }.value

        XCTAssertEqual(published, outcome)
        XCTAssertTrue(didRetry)
    }

    @MainActor
    func testHealthExportSkipsPermissionPromptWhenAccountSwitchesDuringPermissionLookup() async {
        signedIn = accountA
        await store.taskWithAccountPinned(to: store.currentAccountScope) {
            let canExport = await HealthKitSavePolicy.canExport(isOwnerCurrent: { self.store.pinnedAccountIsCurrent }) {
                await self.switchToB()
                return true
            } requestPermission: {
                XCTFail("A's export cannot show a prompt to B")
            } isAlreadySaved: {
                XCTFail("Export must have stopped")
                return false
            }
            XCTAssertFalse(canExport)
        }.value
    }

    @MainActor
    func testHealthExportStopsIfAccountChangesDuringPermissionPrompt() async {
        signedIn = accountA
        await store.taskWithAccountPinned(to: store.currentAccountScope) {
            let canExport = await HealthKitSavePolicy.canExport(isOwnerCurrent: { self.store.pinnedAccountIsCurrent }) {
                true
            } requestPermission: {
                await self.switchToB()
            } isAlreadySaved: {
                XCTFail("Export must have stopped after the permission sheet")
                return false
            }
            XCTAssertFalse(canExport)
        }.value
    }

    @MainActor
    func testHealthExportStopsIfAccountChangesDuringDuplicateLookup() async {
        signedIn = accountA
        await store.taskWithAccountPinned(to: store.currentAccountScope) {
            let canExport = await HealthKitSavePolicy.canExport(isOwnerCurrent: { self.store.pinnedAccountIsCurrent }) {
                false
            } requestPermission: {
                XCTFail("The permission sheet was unnecessary")
            } isAlreadySaved: {
                await self.switchToB()
                return false
            }
            XCTAssertFalse(canExport)
        }.value
    }

    private func finishOutcome() -> PostActivityOutcome {
        PostActivityOutcome(canonicalRun: makeRun(), report: nil, completedWorkout: nil,
                            didCompletePlannedWorkout: false, debrief: nil)
    }

    // MARK: - Helpers

    private func writeLegacyRuns(_ runs: [RecordedRun]) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        defaults.set(try encoder.encode(runs), forKey: "runsmart.runs")
    }

    func testOwnerHistoryMapsNativeRunAndCachesOffline() async throws {
        signedIn = accountA
        let owner = try XCTUnwrap(UUID(uuidString: accountA))
        let id = UUID()
        let row = HistoryRunRow(auth_user_id: owner, source_provider: "runsmart_ios",
                                source_activity_id: id.uuidString.lowercased(), completed_at: Date(),
                                distance: 9.2, duration: 2760, pace: nil, heart_rate: nil, last_synced_at: nil)
        XCTAssertNil(row.recordedRun(owner: UUID()))
        let run = try XCTUnwrap(row.recordedRun(owner: owner))
        let first = await store.historyIncludingServer(garmin: []) { [run] }
        XCTAssertEqual(first.map(\.id), [id])
        XCTAssertEqual(run.distanceMeters, 9200)
        XCTAssertEqual(run.averagePaceSecondsPerKm, 300, accuracy: 0.001)
        let offline = await store.historyIncludingServer(garmin: []) { throw URLError(.notConnectedToInternet) }
        XCTAssertEqual(offline.map(\.id), [id])
        XCTAssertTrue(store.removeRun(run))
        let deleted = await store.historyIncludingServer(garmin: []) { [run] }
        XCTAssertTrue(deleted.isEmpty)
        signedIn = accountB
        let other = await store.historyIncludingServer(garmin: []) { throw URLError(.notConnectedToInternet) }
        XCTAssertTrue(other.isEmpty)
    }

    func testDeletedServerOnlyHealthRunStaysHidden() async {
        signedIn = accountA
        var run = makeRun()
        run.source = .healthKit
        run.providerActivityID = run.id.uuidString
        _ = await store.historyIncludingServer(garmin: []) { [run] }
        XCTAssertTrue(store.hideDeletedHealthWorkout(providerActivityID: run.id.uuidString))
        let result = await store.historyIncludingServer(garmin: []) { [run] }
        XCTAssertTrue(result.isEmpty)
    }

    func testLocalWinsAndDeletionSurvivesServerRefresh() async {
        signedIn = accountA
        let run = makeRun()
        store.saveRun(run)
        var remote = run
        remote.distanceMeters = 1
        let merged = await store.historyIncludingServer(garmin: []) { [remote] }
        XCTAssertEqual(merged.map(\.distanceMeters), [run.distanceMeters])
        store.removeRun(run)
        let refreshed = await store.historyIncludingServer(garmin: []) { [remote] }
        XCTAssertTrue(refreshed.isEmpty)
    }

    func testServerErrorKeepsLocalAndSwitchDiscardsResponse() async {
        signedIn = accountA
        let run = makeRun()
        store.saveRun(run)
        let fallback = await store.historyIncludingServer(garmin: []) { throw URLError(.notConnectedToInternet) }
        XCTAssertEqual(fallback.map(\.id), [run.id])
        let switched = await store.historyIncludingServer(garmin: []) {
            self.signedIn = self.accountB
            return [run]
        }
        XCTAssertTrue(switched.isEmpty)
        let other = await store.historyIncludingServer(garmin: []) { throw URLError(.notConnectedToInternet) }
        XCTAssertTrue(other.isEmpty)
        XCTAssertTrue(store.loadRuns().isEmpty)
    }

    func testHealthDeletionBeforeFirstServerRead() async {
        signedIn = accountA
        var run = makeRun()
        run.source = .healthKit
        run.providerActivityID = run.id.uuidString
        XCTAssertFalse(store.hideDeletedHealthWorkout(providerActivityID: run.id.uuidString))
        let history = await store.historyIncludingServer(garmin: []) { [run] }
        XCTAssertTrue(history.isEmpty)
    }

    func testLegacyDisconnectAndBackgroundObserverRespectCurrentOwner() async {
        signedIn = accountB
        defaults.set(false, forKey: "healthkit.connectionIntent")
        let choice = HealthKitConnectionIntent.load(defaults, store: store)
        XCTAssertEqual(HealthKitSyncService.WorkoutExport.status(.sharingAuthorized, intent: choice), .disconnected)
        HealthKitConnectionIntent.save(false, defaults, store: store)
        signedIn = accountA
        HealthKitConnectionIntent.save(true, defaults, store: store)
        XCTAssertTrue(HealthKitConnectionIntent.connected(defaults, store: store))
        await store.withAccountPinned {
            self.signedIn = self.accountB
            XCTAssertFalse(HealthKitConnectionIntent.connected(self.defaults, store: self.store))
        }
        XCTAssertFalse(HealthKitConnectionIntent.connected(defaults, store: store))
        signedIn = UUID().uuidString
        defaults.set(true, forKey: "healthkit.connectionIntent")
        XCTAssertFalse(HealthKitConnectionIntent.connected(defaults, store: store))
    }

    func testHealthConnectionIntentStaysWithOwnerAcrossSwitch() async {
        signedIn = accountA
        HealthKitConnectionIntent.save(true, defaults, store: store)
        await store.withAccountPinned {
            self.signedIn = self.accountB
            HealthKitConnectionIntent.save(false, self.defaults, store: self.store)
        }
        XCTAssertNil(HealthKitConnectionIntent.load(defaults, store: store))
        HealthKitConnectionIntent.save(false, defaults, store: store)
        signedIn = accountA
        XCTAssertEqual(HealthKitConnectionIntent.load(defaults, store: store), true)
        signedIn = accountB
        XCTAssertEqual(HealthKitConnectionIntent.load(defaults, store: store), false)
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

    private func makeReport() -> RunReportDetail {
        RunSmartPreviewData.runReportDetails[0]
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


/// The run recorder and its crash checkpoint belong to the account that started the run.
@MainActor
final class RunRecorderAccountOwnershipTests: XCTestCase {
    private let accountA = "AAAAAAAA-0000-0000-0000-0000000000A1"
    private let accountB = "BBBBBBBB-0000-0000-0000-0000000000B2"
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var signedIn: String?
    private var store: RunSmartLocalStore!
    private var directory: URL!

    override func setUp() async throws {
        suiteName = "RunRecorderAccountOwnershipTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        signedIn = accountA
        store = RunSmartLocalStore(defaults: defaults, accountID: { [unowned self] in self.signedIn })
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("recorder-ownership-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        RunCheckpointStore.flush()
        try? FileManager.default.removeItem(at: directory)
        defaults.removePersistentDomain(forName: suiteName)
    }

    private var checkpointStore: RunCheckpointStore { RunCheckpointStore(directoryURL: directory) }

    private func makeRecorder() -> RunRecorder {
        let recorder = RunRecorder(store: store, checkpointStore: checkpointStore)
        recorder.authorizationStatusProvider = { .authorizedWhenInUse }
        return recorder
    }

    private func location(_ latitude: Double, _ time: Date) -> CLLocation {
        CLLocation(coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: 34.78), altitude: 0,
                   horizontalAccuracy: 8, verticalAccuracy: -1, timestamp: time)
    }

    private func recordShortRun(_ recorder: RunRecorder) {
        let now = Date()
        recorder.startAcquiringLocation(startLocationUpdates: false)
        recorder.handleLocationUpdates([location(32.0800, now)], now: now)
        let later = now.addingTimeInterval(5)
        recorder.handleLocationUpdates([location(32.0803, later)], now: later)
    }

    private func switchAccount(to account: String?) {
        signedIn = account
        NotificationCenter.default.post(name: .runSmartAccountDidChange, object: nil)
    }

    private func checkpoint(for account: String) -> RunSessionCheckpoint? {
        checkpointStore.scoped(to: account.lowercased()).load()
    }

    func testAccountChangeStopsRecordingAndClearsGPSState() throws {
        let recorder = makeRecorder()
        defer { recorder.discard() }
        recorder.activeWorkoutTitle = "A's workout"
        recordShortRun(recorder)
        let route = recorder.routePoints
        XCTAssertGreaterThan(route.count, 1)

        switchAccount(to: accountB)

        XCTAssertEqual(recorder.phase, .ready)
        XCTAssertNil(recorder.runOwnerScope)
        XCTAssertNil(recorder.activeWorkoutTitle)
        XCTAssertNil(recorder.currentRunStartedAt)
        XCTAssertTrue(recorder.routePoints.isEmpty)
        XCTAssertTrue(recorder.displayRoutePoints.isEmpty)
        XCTAssertEqual(recorder.movingSeconds, 0)
        XCTAssertNil(recorder.pendingRecovery)
        XCTAssertNil(recorder.finish())
        recorder.handleLocationFailure(CLError(.denied))
        XCTAssertNil(recorder.pendingRecovery)
        XCTAssertTrue(store.loadRuns().isEmpty)
        XCTAssertEqual(try XCTUnwrap(checkpoint(for: accountA)).routePoints, route)
        switchAccount(to: accountA)
        XCTAssertEqual(recorder.pendingRecovery?.routePoints, route)
    }

    func testAccountChangeStopsPausedRunAndPreservesPauseForOwner() {
        let recorder = makeRecorder()
        defer { recorder.discard() }
        recordShortRun(recorder)
        recorder.pause()
        XCTAssertEqual(recorder.phase, .paused)

        switchAccount(to: nil)
        switchAccount(to: accountB)
        recorder.resume()
        recorder.discard()

        XCTAssertEqual(recorder.phase, .ready)
        XCTAssertTrue(recorder.routePoints.isEmpty)
        XCTAssertNil(recorder.pendingRecovery)
        XCTAssertEqual(checkpoint(for: accountA)?.wasPaused, true)
        switchAccount(to: accountA)
        recorder.resumeRecoveredRun(startLocationUpdates: false)
        XCTAssertEqual(recorder.phase, .paused)
        XCTAssertFalse(recorder.routePoints.isEmpty)
    }

    func testAccountChangeCancelsGPSAcquisition() {
        let recorder = makeRecorder()
        recorder.startAcquiringLocation(startLocationUpdates: false)
        XCTAssertEqual(recorder.phase, .acquiringLocation)

        switchAccount(to: accountB)
        recorder.startWithoutFix()

        XCTAssertEqual(recorder.phase, .ready)
        XCTAssertNil(recorder.acquiringStartedAt)
        XCTAssertNil(checkpoint(for: accountA))
        XCTAssertNil(checkpoint(for: accountB))
    }

    func testLocationDenialAfterIdentityChangesCannotPublishAsB() {
        let recorder = makeRecorder()
        recordShortRun(recorder)
        signedIn = accountB // The auth-state notification has yet to arrive.

        recorder.handleLocationFailure(CLError(.denied))

        XCTAssertEqual(recorder.phase, .ready)
        XCTAssertNil(recorder.pendingRecovery)
        XCTAssertNil(recorder.saveRecoveredRun())
        XCTAssertNotNil(checkpoint(for: accountA))
        XCTAssertNil(checkpoint(for: accountB))
    }

    func testEveryRecoveryActionChecksOwnershipEvenBeforeAuthNotification() {
        checkpointStore.scoped(to: accountA.lowercased()).save(legacyCheckpoint(owner: accountA.lowercased()))
        for action: (RunRecorder) -> Void in [
            {
                XCTAssertFalse($0.canResumeRecoveredRun)
                $0.resumeRecoveredRun(startLocationUpdates: false)
            },
            { XCTAssertNil($0.saveRecoveredRun()) },
            { $0.discardRecoveredRun() }
        ] {
            signedIn = accountA
            let recorder = makeRecorder()
            XCTAssertNotNil(recorder.pendingRecovery)
            signedIn = accountB

            action(recorder)

            XCTAssertEqual(recorder.phase, .ready)
            XCTAssertNil(recorder.pendingRecovery)
            XCTAssertTrue(store.loadRuns().isEmpty)
            XCTAssertNotNil(checkpoint(for: accountA))
        }
    }

    func testStartingBRunPreservesAsCheckpointWithoutSavingOrProcessingIt() throws {
        let recorder = makeRecorder()
        defer { recorder.discard() }
        recordShortRun(recorder)
        switchAccount(to: accountB)
        let a = try XCTUnwrap(checkpoint(for: accountA))
        recorder.onRecoveredRunAutoSaved = { _, _ in XCTFail("B cannot process A's recovery") }

        recordShortRun(recorder)

        XCTAssertEqual(checkpoint(for: accountA), a)
        XCTAssertNotNil(checkpoint(for: accountB))
        XCTAssertTrue(store.loadRuns().isEmpty)
        recorder.discard()
        switchAccount(to: accountA)
        XCTAssertTrue(store.loadRuns().isEmpty)
        XCTAssertEqual(recorder.pendingRecovery, a)
    }

    func testDeletingAStopsQueuedAndLaterWritesAndKeepsBsCheckpoint() throws {
        let recorder = makeRecorder()
        defer { recorder.discard() }
        recordShortRun(recorder)
        switchAccount(to: accountB)
        recordShortRun(recorder)
        switchAccount(to: accountA)
        recorder.resumeRecoveredRun(startLocationUpdates: false)
        let b = try XCTUnwrap(checkpoint(for: accountB))

        store.clearUserData(accountID: accountA, checkpointStore: checkpointStore)
        recorder.tick(now: Date().addingTimeInterval(60))
        recorder.handleLocationFailure(CLError(.denied))
        XCTAssertNil(recorder.finish())

        XCTAssertNil(checkpoint(for: accountA))
        XCTAssertEqual(checkpoint(for: accountB), b)
        XCTAssertNil(recorder.pendingRecovery)
        XCTAssertTrue(store.loadRuns().isEmpty)

        switchAccount(to: accountB)
        let relaunched = makeRecorder()
        XCTAssertEqual(relaunched.pendingRecovery, b)
        recordShortRun(relaunched)
        defer { relaunched.discard() }
        XCTAssertNil(checkpoint(for: accountA))
        signedIn = accountA
        XCTAssertTrue(store.loadRuns().isEmpty)
    }

    func testDeletingARemovesLegacyOwnedFileAndLeavesBRecording() {
        checkpointStore.save(legacyCheckpoint(owner: accountA.lowercased()))
        signedIn = accountB
        let recorder = makeRecorder()
        defer { recorder.discard() }
        recordShortRun(recorder)

        store.clearUserData(accountID: accountA, checkpointStore: checkpointStore)
        recorder.refreshPendingRecoveryForCurrentAccount()

        XCTAssertNil(checkpointStore.load())
        XCTAssertNotNil(checkpoint(for: accountB))
        XCTAssertEqual(recorder.phase, .recording)
        XCTAssertFalse(recorder.routePoints.isEmpty)
    }

    func testLegacyCheckpointIsClaimedOnceByStoredStartupOwner() {
        checkpointStore.save(legacyCheckpoint())
        XCTAssertTrue(checkpointStore.migrateLegacyCheckpoint(startupOwnerID: accountA, defaults: defaults))
        signedIn = accountB

        let recorder = makeRecorder()
        XCTAssertFalse(checkpointStore.migrateLegacyCheckpoint(startupOwnerID: accountB, defaults: defaults))
        XCTAssertNil(recorder.pendingRecovery)
        XCTAssertNil(recorder.saveRecoveredRun())

        switchAccount(to: accountA)
        XCTAssertEqual(recorder.pendingRecovery?.ownerScope, accountA.lowercased())
        XCTAssertNotNil(recorder.saveRecoveredRun())
    }

    func testAlreadyOwnedLegacyCheckpointKeepsItsOwnerAtBsStartup() {
        checkpointStore.save(legacyCheckpoint(owner: accountA.lowercased()))
        signedIn = accountB

        XCTAssertTrue(checkpointStore.migrateLegacyCheckpoint(startupOwnerID: accountB, defaults: defaults))
        XCTAssertNil(makeRecorder().pendingRecovery)
        XCTAssertEqual(checkpoint(for: accountA)?.ownerScope, accountA.lowercased())
    }

    func testLegacyCheckpointWithoutStoredSessionIsQuarantinedBeforeBSignsIn() {
        signedIn = nil
        checkpointStore.save(legacyCheckpoint())
        XCTAssertTrue(checkpointStore.migrateLegacyCheckpoint(startupOwnerID: nil, defaults: defaults))
        let recorder = makeRecorder()
        switchAccount(to: accountB)

        XCTAssertFalse(checkpointStore.migrateLegacyCheckpoint(startupOwnerID: accountB, defaults: defaults))
        XCTAssertNil(recorder.pendingRecovery)
        XCTAssertNil(recorder.saveRecoveredRun())
        XCTAssertNil(checkpointStore.load())
        let quarantine = directory.appendingPathComponent("unassigned-run-checkpoints")
        XCTAssertEqual(try? FileManager.default.contentsOfDirectory(atPath: quarantine.path).count, 1)
    }

    func testFailedLegacyClaimRetainsTheStartupOwnerOnRetry() throws {
        checkpointStore.save(legacyCheckpoint())
        RunCheckpointStore.flush()
        let scopes = directory.appendingPathComponent("run-checkpoints")
        try Data().write(to: scopes) // Block creation of the scoped checkpoint directory.
        XCTAssertFalse(checkpointStore.migrateLegacyCheckpoint(startupOwnerID: accountA, defaults: defaults))
        try FileManager.default.removeItem(at: scopes)

        XCTAssertTrue(checkpointStore.migrateLegacyCheckpoint(startupOwnerID: accountB, defaults: defaults))

        XCTAssertEqual(checkpoint(for: accountA)?.ownerScope, accountA.lowercased())
        XCTAssertNil(checkpoint(for: accountB))
    }

    func testLegacyConflictKeepsTheCurrentCheckpointAndDeletionPurgesTheOwnersDirectory() throws {
        let owner = accountA.lowercased()
        var current = legacyCheckpoint(owner: owner)
        current.distanceMeters = 100
        let owned = checkpointStore.scoped(to: owner)
        let ownedDirectory = try XCTUnwrap(owned.directoryURL)
        owned.save(current)
        checkpointStore.save(legacyCheckpoint())

        XCTAssertTrue(checkpointStore.migrateLegacyCheckpoint(startupOwnerID: accountA, defaults: defaults))
        XCTAssertEqual(owned.load(), current)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: ownedDirectory.path).count, 2)
        store.clearUserData(accountID: accountA, checkpointStore: checkpointStore)
        XCTAssertFalse(FileManager.default.fileExists(atPath: ownedDirectory.path))
    }

    func testOwnerlessCheckpointNeverFollowsBWhenMigrationIsPending() {
        checkpointStore.save(legacyCheckpoint())
        signedIn = accountB

        let recorder = makeRecorder()

        XCTAssertNil(recorder.pendingRecovery)
        XCTAssertNil(recorder.saveRecoveredRun())
        recorder.discardRecoveredRun()
        XCTAssertNotNil(checkpointStore.load())
    }

    private func legacyCheckpoint(owner: String? = nil) -> RunSessionCheckpoint {
        let start = Date().addingTimeInterval(-600)
        let points = (0..<3).map {
            RunRoutePoint(latitude: 32.08 + Double($0) * 0.0003, longitude: 34.78,
                          timestamp: start.addingTimeInterval(Double($0) * 5), horizontalAccuracy: 8, altitude: nil)
        }
        return RunSessionCheckpoint(
            startedAt: start, accumulatedPausedSeconds: 0, pausedAt: nil, wasPaused: false,
            routePoints: points, distanceMeters: 66, workoutTitle: nil, savedAt: start.addingTimeInterval(480),
            ownerScope: owner
        )
    }
}
