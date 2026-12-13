import XCTest
@testable import IOS_RunSmart_app

final class HealthKitAnchoredImportTests: XCTestCase {
    func testBackgroundWakeWhileSignedOutImportsNothing() {
        XCTAssertFalse(HealthSyncGate.allows(trigger: .background, signedInUserID: nil))
        XCTAssertTrue(HealthSyncGate.allows(trigger: .background, signedInUserID: UUID()))
        XCTAssertTrue(HealthSyncGate.allows(trigger: .manual, signedInUserID: UUID()))
    }

    func testOnlyOneHealthImportRunsAtATime() {
        let gate = HealthSyncGate()
        XCTAssertTrue(gate.claim())
        XCTAssertFalse(gate.claim(), "a manual sync must not overlap a background one")
        gate.release()
        XCTAssertTrue(gate.claim())
        gate.release()
    }

    func testAWakeDuringAnImportReadsOnceMoreAfterIt() {
        let gate = HealthSyncGate()
        XCTAssertTrue(gate.claim())
        XCTAssertFalse(gate.claim())
        XCTAssertFalse(gate.claim(), "several wakes still mean one more read")
        XCTAssertNotNil(gate.finish(), "the running import reads again")
        XCTAssertFalse(gate.claim(), "the gate stays held during that read")
        XCTAssertNotNil(gate.finish())
        XCTAssertNil(gate.finish())
        XCTAssertTrue(gate.claim(), "free once nothing is waiting")
        XCTAssertNil(gate.finish())
    }

    func testAQueuedManualTapKeepsManualSemantics() {
        let gate = HealthSyncGate()
        XCTAssertTrue(gate.claim(trigger: .background))
        XCTAssertFalse(gate.claim(trigger: .background))
        XCTAssertFalse(gate.claim(trigger: .manual))
        XCTAssertFalse(gate.claim(trigger: .background), "a later wake must not downgrade the tap")
        XCTAssertEqual(gate.finish(), .manual)
        XCTAssertNil(gate.finish())

        XCTAssertTrue(gate.claim(trigger: .manual))
        XCTAssertFalse(gate.claim(trigger: .background))
        XCTAssertEqual(gate.finish(), .background)
        XCTAssertNil(gate.finish())
    }

    func testDisconnectEndsTheConnectionAnImportStartedIn() {
        let gate = HealthSyncGate()
        let before = gate.connectionGeneration
        XCTAssertTrue(gate.claim(trigger: .manual))
        XCTAssertFalse(gate.claim(trigger: .background))
        gate.disconnect()
        XCTAssertNotEqual(gate.connectionGeneration, before, "the running import must stop writing")
        XCTAssertNil(gate.finish(), "no follow-up read after Disconnect")
    }

    func testBackgroundRegistrationFollowsTheRunnersChoice() {
        XCTAssertTrue(HealthKitConnectionIntent.shouldRegister(intent: true, storedState: .error),
                      "a sync error must not stop background delivery after relaunch")
        XCTAssertFalse(HealthKitConnectionIntent.shouldRegister(intent: false, storedState: .connected))
        XCTAssertTrue(HealthKitConnectionIntent.shouldRegister(intent: nil, storedState: .connected))
        XCTAssertFalse(HealthKitConnectionIntent.shouldRegister(intent: nil, storedState: .error))

        let defaults = UserDefaults(suiteName: "HealthKitConnectionIntentTests")!
        defaults.removePersistentDomain(forName: "HealthKitConnectionIntentTests")
        XCTAssertNil(HealthKitConnectionIntent.load(defaults))
        HealthKitConnectionIntent.save(true, defaults)
        XCTAssertEqual(HealthKitConnectionIntent.load(defaults), true)
        HealthKitConnectionIntent.save(false, defaults)
        XCTAssertEqual(HealthKitConnectionIntent.load(defaults), false)
    }

    func testStoredPendingWorkJoinsEveryImport() {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        func run(_ id: String) -> RecordedRun {
            var run = RecordedRun(id: UUID(), source: .healthKit, startedAt: start, endedAt: start.addingTimeInterval(1800),
                                  distanceMeters: 5000, movingTimeSeconds: 1800, averagePaceSecondsPerKm: 360, routePoints: [])
            run.providerActivityID = id
            return run
        }
        let owner = UUID()
        var upload = run("upload")
        upload.healthUploadPending = true
        upload.healthUploadOwnerID = owner
        var completion = run("completion")
        completion.healthCompletionRecovery = HealthKitCompletionRecovery(ownerID: owner)
        var hidden = run("hidden")
        hidden.healthUploadPending = true
        hidden.healthUploadOwnerID = owner
        let done = run("done")
        var alreadyRead = run("read")
        alreadyRead.healthUploadPending = true
        alreadyRead.healthUploadOwnerID = owner

        var batch = HealthKitImportBatch()
        batch.imported = [alreadyRead]
        batch.addStoredPendingWork([upload, completion, hidden, done, alreadyRead], ownerID: owner,
                                   isHidden: { $0.providerActivityID == "hidden" })

        XCTAssertEqual(batch.uploadRetries.compactMap(\.providerActivityID), ["upload"])
        XCTAssertEqual(batch.retries.compactMap(\.providerActivityID), ["completion"])
    }

    func testStoredPendingWorkStaysWithTheAccountThatStagedIt() {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        let accountA = UUID(), accountB = UUID()
        var upload = RecordedRun(id: UUID(), source: .healthKit, startedAt: start, endedAt: start.addingTimeInterval(1800),
                                 distanceMeters: 5000, movingTimeSeconds: 1800, averagePaceSecondsPerKm: 360, routePoints: [])
        upload.providerActivityID = "a-upload"
        upload.healthUploadPending = true
        upload.healthUploadOwnerID = accountA
        var legacy = upload
        legacy.providerActivityID = "legacy"
        legacy.healthUploadOwnerID = nil
        var completion = upload
        completion.providerActivityID = "a-completion"
        completion.healthUploadPending = nil
        completion.healthCompletionRecovery = HealthKitCompletionRecovery(ownerID: accountA)

        var asB = HealthKitImportBatch()
        asB.addStoredPendingWork([upload, legacy, completion], ownerID: accountB, isHidden: { _ in false })
        XCTAssertTrue(asB.uploadRetries.isEmpty, "account B must not upload account A's run")
        XCTAssertTrue(asB.retries.isEmpty)

        var signedOut = HealthKitImportBatch()
        signedOut.addStoredPendingWork([upload, completion], ownerID: nil, isHidden: { _ in false })
        XCTAssertTrue(signedOut.uploadRetries.isEmpty && signedOut.retries.isEmpty)

        var asA = HealthKitImportBatch()
        asA.addStoredPendingWork([upload, legacy, completion], ownerID: accountA, isHidden: { _ in false })
        XCTAssertEqual(asA.uploadRetries.compactMap(\.providerActivityID), ["a-upload"])
        XCTAssertEqual(asA.retries.compactMap(\.providerActivityID), ["a-completion"])
    }

    func testStagingRecordsWhichAccountOwnsTheUpload() {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        let owner = UUID()
        var raw = RecordedRun(id: UUID(), source: .healthKit, startedAt: start, endedAt: start.addingTimeInterval(1800),
                              distanceMeters: 5000, movingTimeSeconds: 1800, averagePaceSecondsPerKm: 360, routePoints: [])
        raw.providerActivityID = "w1"
        var saved: [RecordedRun] = []
        _ = HealthKitImportBatch.apply([raw], existing: [], completionOwnerID: owner,
                                       isHidden: { _ in false }, save: { saved.append($0) })
        XCTAssertEqual(saved.first?.healthUploadOwnerID, owner)
        XCTAssertEqual(saved.first?.healthUploadPending, true)
    }

    func testFailedPlanLookupsAreReadAgainByIdForTheirAccountOnly() {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let owner = UUID()
        func run(_ id: UUID, daysAgo: Double, owner runOwner: UUID?, failed: Bool = true) -> RecordedRun {
            let start = now.addingTimeInterval(-daysAgo * 86_400)
            var run = RecordedRun(id: UUID(), source: .healthKit, startedAt: start, endedAt: start.addingTimeInterval(1800),
                                  distanceMeters: 5000, movingTimeSeconds: 1800, averagePaceSecondsPerKm: 360, routePoints: [])
            run.providerActivityID = id.uuidString
            run.healthPlanLookupFailed = failed
            run.healthCompletionRecovery = HealthKitCompletionRecovery(ownerID: runOwner)
            return run
        }
        let old = UUID(), recent = UUID(), other = UUID(), fine = UUID(), hidden = UUID()
        let stored = [run(old, daysAgo: 30, owner: owner), run(recent, daysAgo: 1, owner: owner),
                      run(other, daysAgo: 2, owner: UUID()), run(fine, daysAgo: 3, owner: owner, failed: false),
                      run(hidden, daysAgo: 4, owner: owner)]
        let hiddenID = hidden.uuidString
        let ids = HealthKitImportBatch.lookupRetryIDs(stored, ownerID: owner,
                                                      isHidden: { $0.providerActivityID == hiddenID })
        XCTAssertEqual(ids, [recent, old], "older than a week still retries; newest first")
        XCTAssertEqual(HealthKitImportBatch.lookupRetryIDs(stored, ownerID: owner, isHidden: { _ in false }, limit: 1), [recent])
        XCTAssertTrue(HealthKitImportBatch.lookupRetryIDs(stored, ownerID: nil, isHidden: { _ in false }).isEmpty)
    }

    private final class MemoryAnchors: HealthKitAnchorStoring {
        var values: [String: Data] = [:]
        var log: [String]
        init(log: [String] = []) { self.log = log }
        func workoutAnchorData(accountKey: String) -> Data? { values[accountKey] }
        func setWorkoutAnchorData(_ data: Data?, accountKey: String) {
            log.append("save-anchor")
            values[accountKey] = data
        }
    }

    private struct FakeWorkout: Equatable { var id: String; var start: Date }

    func testManualSyncWithEmptyHistoryReplays180DaysDespiteStoredAnchor() async {
        let anchors = MemoryAnchors()
        let old = Data("old".utf8)
        anchors.values = ["a": old, "b": old]
        let now = Date()
        let workouts = [30, 179, 181].map { days in
            FakeWorkout(id: String(days), start: Calendar.current.date(byAdding: .day, value: -days, to: now)!)
        }
        let outcome = await HealthKitAnchoredImport.run(
            accountKey: "a", anchors: anchors, plan: .manual(localRunCount: 0),
            fetch: { previous in
                XCTAssertNil(previous)
                return HealthKitAnchoredChanges(workouts: workouts, deletedWorkoutIDs: [], newAnchorData: Data([1]))
            },
            stage: { samples, first in
                XCTAssertTrue(first)
                let selected = HealthKitAnchoredImport.firstImportSelection(
                    samples, startDate: \.start, now: now, lookbackDays: 180, limit: 100)
                XCTAssertEqual(selected.map(\.id), ["30", "179"])
                return selected.count
            },
            hideDeleted: { _ in XCTFail("No incremental deletes during initial import"); return 0 }
        )
        XCTAssertEqual(outcome.stagedCount, 2)
        XCTAssertEqual(anchors.values["a"], Data([1]))
        XCTAssertEqual(anchors.values["b"], old)
    }

    func testManualRecoveryFailurePreservesOldAnchor() async {
        let anchors = MemoryAnchors()
        anchors.values["a"] = Data([2])
        let outcome = await HealthKitAnchoredImport.run(
            accountKey: "a", anchors: anchors, plan: .manual(localRunCount: 0),
            fetch: { _ -> HealthKitAnchoredChanges<FakeWorkout>? in nil },
            stage: { _, _ in XCTFail(); return 0 }, hideDeleted: { _ in XCTFail(); return 0 })
        XCTAssertTrue(outcome.readFailed)
        XCTAssertEqual(anchors.values["a"], Data([2]))
    }

    func testFailedHistoricalRefreshCanRetryEvenWhenIncrementalRunArrives() async {
        let anchors = MemoryAnchors()
        anchors.values["a"] = Data([1])
        let recent = FakeWorkout(id: "new", start: Date())
        let older = FakeWorkout(id: "older", start: Date().addingTimeInterval(-30 * 86400))
        var local = ["original"]
        var deletions = 0
        for attempt in 1...2 {
            let result = await HealthKitAnchoredImport.run(
                accountKey: "a", anchors: anchors, plan: .manual(localRunCount: local.count),
                fetch: { previous in
                    XCTAssertEqual(previous, Data([1]))
                    return HealthKitAnchoredChanges(workouts: [recent], deletedWorkoutIDs: ["deleted"],
                                                   newAnchorData: Data([2]))
                },
                additionalWorkouts: { _ in attempt == 1 ? nil : [older] },
                stage: { samples, _ in
                    local += samples.map(\.id)
                    return samples.count
                },
                hideDeleted: { ids in deletions += ids.count; return ids.count })
            XCTAssertEqual(result.readFailed, attempt == 1)
            if attempt == 1 {
                XCTAssertEqual(local, ["original"])
                XCTAssertEqual(deletions, 0)
                XCTAssertEqual(anchors.values["a"], Data([1]))
            }
        }
        XCTAssertEqual(local, ["original", "new", "older"])
        XCTAssertEqual(deletions, 1)
        XCTAssertEqual(anchors.values["a"], Data([2]))
    }

    func testOnlySparseManualHistoryExpandsTheIncrementalRefresh() {
        typealias Plan = HealthKitAnchoredImport.ReadPlan
        XCTAssertFalse(Plan.background.restartFromHistory)
        XCTAssertFalse(Plan.background.needsHistoricalRefresh)
        XCTAssertFalse(Plan.manual(localRunCount: 1).restartFromHistory)
        XCTAssertTrue(Plan.manual(localRunCount: 1).needsHistoricalRefresh)
        XCTAssertFalse(Plan.manual(localRunCount: 2).needsHistoricalRefresh)
    }

    func testAnchorIsSavedOnlyAfterStagingAndHiding() async {
        let anchors = MemoryAnchors()
        anchors.values["user-a"] = Data("old".utf8)

        let outcome = await HealthKitAnchoredImport.run(
            accountKey: "user-a",
            anchors: anchors,
            fetch: { previous in
                XCTAssertEqual(previous, Data("old".utf8))
                return HealthKitAnchoredChanges(workouts: [FakeWorkout(id: "w1", start: Date())], deletedWorkoutIDs: ["gone"], newAnchorData: Data("new".utf8))
            },
            stage: { workouts, isFirst in
                anchors.log.append("stage")
                XCTAssertFalse(isFirst)
                return workouts.count
            },
            hideDeleted: { ids in
                anchors.log.append("hide")
                return ids.count
            }
        )

        XCTAssertEqual(anchors.log, ["stage", "hide", "save-anchor"])
        XCTAssertEqual(anchors.values["user-a"], Data("new".utf8))
        XCTAssertEqual(outcome, .init(stagedCount: 1, hiddenCount: 1, anchorSaved: true, readFailed: false, wasFirstImport: false))
    }

    func testFailedReadKeepsTheOldAnchor() async {
        let anchors = MemoryAnchors()
        anchors.values["user-a"] = Data("old".utf8)
        var staged = false

        let outcome = await HealthKitAnchoredImport.run(
            accountKey: "user-a",
            anchors: anchors,
            fetch: { (_: Data?) -> HealthKitAnchoredChanges<FakeWorkout>? in nil },
            stage: { _, _ in staged = true; return 0 },
            hideDeleted: { _ in 0 }
        )

        XCTAssertTrue(outcome.readFailed)
        XCTAssertFalse(staged)
        XCTAssertEqual(anchors.values["user-a"], Data("old".utf8))
        XCTAssertFalse(anchors.log.contains("save-anchor"))
    }

    func testAnchorsArePerAccount() async {
        let anchors = MemoryAnchors()
        anchors.values["user-a"] = Data("a-anchor".utf8)
        var seenPrevious: Data?? = .none

        let outcome = await HealthKitAnchoredImport.run(
            accountKey: "user-b",
            anchors: anchors,
            fetch: { previous in
                seenPrevious = .some(previous)
                return HealthKitAnchoredChanges<FakeWorkout>(workouts: [], deletedWorkoutIDs: [], newAnchorData: Data("b-anchor".utf8))
            },
            stage: { _, _ in 0 },
            hideDeleted: { _ in 0 }
        )

        XCTAssertEqual(seenPrevious, .some(nil))
        XCTAssertTrue(outcome.wasFirstImport)
        XCTAssertEqual(anchors.values["user-a"], Data("a-anchor".utf8))
        XCTAssertEqual(anchors.values["user-b"], Data("b-anchor".utf8))
    }

    func testDeletionsAreIgnoredOnTheFirstImport() async {
        let anchors = MemoryAnchors()
        var hideCalled = false

        let outcome = await HealthKitAnchoredImport.run(
            accountKey: "user-a",
            anchors: anchors,
            fetch: { _ in HealthKitAnchoredChanges<FakeWorkout>(workouts: [], deletedWorkoutIDs: ["old-delete"], newAnchorData: Data("a".utf8)) },
            stage: { _, isFirst in XCTAssertTrue(isFirst); return 0 },
            hideDeleted: { _ in hideCalled = true; return 1 }
        )

        XCTAssertFalse(hideCalled)
        XCTAssertEqual(outcome.hiddenCount, 0)
    }

    func testAccountKeyIsLowercasedUUIDOrGuest() {
        let id = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!
        XCTAssertEqual(HealthKitAnchoredImport.accountKey(for: id), "6f9619ff-8b86-d011-b42d-00c04fc964ff")
        XCTAssertEqual(HealthKitAnchoredImport.accountKey(for: nil), "guest")
    }

    func testFirstImportKeepsTheNewest100From180Days() {
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let day: TimeInterval = 86_400
        var workouts = (0..<150).map { FakeWorkout(id: "recent-\($0)", start: now.addingTimeInterval(-Double($0) * day / 2)) }
        workouts.append(FakeWorkout(id: "too-old", start: now.addingTimeInterval(-200 * day)))

        let selected = HealthKitAnchoredImport.firstImportSelection(
            workouts.shuffled(), startDate: \.start, now: now, lookbackDays: 180, limit: 100
        )

        XCTAssertEqual(selected.count, 100)
        XCTAssertEqual(selected.first?.id, "recent-0")
        XCTAssertFalse(selected.contains { $0.id == "too-old" })
        XCTAssertEqual(selected, selected.sorted { $0.start > $1.start })
    }

    func testBackgroundWakeOnlySavesASuccessfulStatus() {
        let failed = ConnectedDeviceStatus(provider: "HealthKit", state: .error, lastSuccessfulSync: nil, permissions: [], message: "Apple Health could not be read.")
        let waiting = ConnectedDeviceStatus(provider: "HealthKit", state: .connected, lastSuccessfulSync: nil, permissions: [], message: "Open the app once.")
        let synced = ConnectedDeviceStatus(provider: "HealthKit", state: .connected, lastSuccessfulSync: Date(), permissions: [], message: "Imported 1")

        XCTAssertFalse(HealthKitBackgroundStatusPolicy.shouldSaveDeviceStatus(trigger: .background, status: failed))
        XCTAssertFalse(HealthKitBackgroundStatusPolicy.shouldSaveDeviceStatus(trigger: .background, status: waiting))
        XCTAssertTrue(HealthKitBackgroundStatusPolicy.shouldSaveDeviceStatus(trigger: .background, status: synced))
        XCTAssertTrue(HealthKitBackgroundStatusPolicy.shouldSaveDeviceStatus(trigger: .manual, status: failed))
    }

    // MARK: - Account switch while a (background) query is pending

    /// One local run list shared by every account, like RunSmartLocalStore.
    private final class SharedRunStore {
        var runs: [String] = []
        var hidden: Set<String> = []
        var writes = 0
    }

    func testAccountSwitchDuringThePendingReadDoesNotTouchTheNewAccountsRuns() async {
        let anchors = MemoryAnchors()
        anchors.values["user-a"] = Data("a-old".utf8)
        let shared = SharedRunStore()
        var signedIn = "user-a"

        let outcome = await HealthKitAnchoredImport.run(
            accountKey: "user-a",
            anchors: anchors,
            isCurrentAccount: { signedIn == "user-a" },
            fetch: { _ in
                // Sign-out, then user B signs in and has their own runs, while A's query is pending.
                signedIn = "user-b"
                shared.runs = ["b-run-1", "b-run-2"]
                return HealthKitAnchoredChanges(workouts: [FakeWorkout(id: "a-new", start: Date())],
                                                deletedWorkoutIDs: ["b-run-1"], newAnchorData: Data("a-new".utf8))
            },
            stage: { workouts, _ in
                shared.writes += 1
                shared.runs += workouts.map(\.id)
                return workouts.count
            },
            hideDeleted: { ids in
                shared.writes += 1
                shared.hidden.formUnion(ids)
                return ids.count
            }
        )

        XCTAssertTrue(outcome.accountChanged)
        XCTAssertEqual(shared.writes, 0, "stale work must not write to the shared store")
        XCTAssertEqual(shared.runs, ["b-run-1", "b-run-2"])
        XCTAssertTrue(shared.hidden.isEmpty)
        XCTAssertEqual(anchors.values["user-a"], Data("a-old".utf8), "A keeps its old anchor and re-reads later")
        XCTAssertNil(anchors.values["user-b"])
        XCTAssertEqual(anchors.log, [])
    }

    func testAccountSwitchWhileStagingSkipsHidingAndTheAnchorSave() async {
        let anchors = MemoryAnchors()
        anchors.values["user-a"] = Data("a-old".utf8)
        var signedIn = "user-a"
        var hideCalled = false

        let outcome = await HealthKitAnchoredImport.run(
            accountKey: "user-a",
            anchors: anchors,
            isCurrentAccount: { signedIn == "user-a" },
            fetch: { _ in
                HealthKitAnchoredChanges(workouts: [FakeWorkout(id: "a-new", start: Date())],
                                         deletedWorkoutIDs: ["b-run-1"], newAnchorData: Data("a-new".utf8))
            },
            stage: { _, _ in
                // The switch lands while staging awaits heart rate and route reads;
                // the real stage closure rechecks before writing and returns 0.
                signedIn = "user-b"
                return 0
            },
            hideDeleted: { _ in hideCalled = true; return 1 }
        )

        XCTAssertTrue(outcome.accountChanged)
        XCTAssertFalse(hideCalled)
        XCTAssertFalse(outcome.anchorSaved)
        XCTAssertEqual(anchors.values["user-a"], Data("a-old".utf8))
        XCTAssertNil(anchors.values["user-b"])
    }

    func testUnchangedAccountStillStagesHidesAndSaves() async {
        let anchors = MemoryAnchors()
        anchors.values["user-a"] = Data("a-old".utf8)

        let outcome = await HealthKitAnchoredImport.run(
            accountKey: "user-a",
            anchors: anchors,
            isCurrentAccount: { true },
            fetch: { _ in
                HealthKitAnchoredChanges(workouts: [FakeWorkout(id: "a-new", start: Date())],
                                         deletedWorkoutIDs: ["gone"], newAnchorData: Data("a-new".utf8))
            },
            stage: { workouts, _ in workouts.count },
            hideDeleted: { $0.count }
        )

        XCTAssertEqual(outcome, .init(stagedCount: 1, hiddenCount: 1, anchorSaved: true, readFailed: false, wasFirstImport: false))
        XCTAssertEqual(anchors.values["user-a"], Data("a-new".utf8))
    }
}
