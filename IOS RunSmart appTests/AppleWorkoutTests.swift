import XCTest
import WorkoutKit
@testable import IOS_RunSmart_app

final class AppleWorkoutTests: XCTestCase {
    private func workout(id: UUID = UUID(), complete: Bool = false) -> WorkoutSummary {
        WorkoutSummary(id: id, scheduledDate: Date().addingTimeInterval(86400), weekday: "Mon", date: "Tomorrow", kind: .intervals, title: "Intervals", distance: "3 x 400m", detail: "90 s recovery", isToday: false, isComplete: complete, targetPaceSecondsPerKm: 300)
    }

    private func makeActivity() -> RecordedRun {
        let start = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970))
        return RecordedRun(id: UUID(), source: .healthKit, startedAt: start, endedAt: start.addingTimeInterval(1800), distanceMeters: 5000, movingTimeSeconds: 1800, averagePaceSecondsPerKm: 360, routePoints: [])
    }

    func testIntervalExportKeepsIdentityAndRecoveryOrder() throws {
        let item = workout()
        let plan = try AppleWorkoutFactory.makePlan(for: item)
        XCTAssertEqual(plan.id, item.id)
        guard case .custom(let custom) = plan.workout else { return XCTFail("Expected custom workout") }
        XCTAssertEqual(custom.warmup?.goal, .time(600, .seconds))
        XCTAssertEqual(custom.cooldown?.goal, .time(600, .seconds))
        let steps = try XCTUnwrap(custom.blocks.first?.steps)
        XCTAssertEqual(steps.map(\.purpose), [.work, .recovery, .work, .recovery, .work])
        XCTAssertEqual(steps[0].step.goal, .distance(400, .meters))
        XCTAssertEqual(steps[1].step.goal, .time(90, .seconds))
        let alert = try XCTUnwrap(steps[0].step.alert as? SpeedRangeAlert)
        XCTAssertEqual(alert.target.lowerBound.converted(to: .metersPerSecond).value, 1000 / 305.0, accuracy: 0.001)
        XCTAssertEqual(alert.target.upperBound.converted(to: .metersPerSecond).value, 1000 / 295.0, accuracy: 0.001)
    }

    func testIncompleteOrCompletedWorkoutCannotExport() {
        var item = workout()
        item.detail = "Recover between reps"
        XCTAssertThrowsError(try AppleWorkoutFactory.makePlan(for: item))
        XCTAssertThrowsError(try AppleWorkoutFactory.makePlan(for: workout(complete: true)))
    }

    func testExplicitIdentityDoesNotFallBackToAnotherWorkout() {
        let item = workout()
        var activity = makeActivity()
        activity.plannedWorkoutID = item.id
        XCTAssertEqual(TrainingPlanRepository.bestWorkoutMatch(for: activity, in: [item])?.id, item.id)
        XCTAssertNil(TrainingPlanRepository.bestWorkoutMatch(for: activity, in: [workout()]))
        var completed = item
        completed.isComplete = true
        XCTAssertNil(TrainingPlanRepository.bestWorkoutMatch(for: activity, in: [completed]))
    }

    func testLateImportKeepsEditsAndPreviouslyAvailableData() {
        var stored = makeActivity()
        stored.title = "My run"
        stored.averageHeartRateBPM = 140
        stored.plannedWorkoutID = UUID()
        stored.healthPlanLookupFailed = true
        var incoming = stored
        incoming.title = nil
        incoming.averageHeartRateBPM = nil
        incoming.plannedWorkoutID = nil
        incoming.healthPlanLookupFailed = nil
        let merged = HealthKitImportMerge.merge(incoming, stored: stored)
        XCTAssertEqual(merged.title, "My run")
        XCTAssertEqual(merged.averageHeartRateBPM, 140)
        XCTAssertEqual(merged.plannedWorkoutID, stored.plannedWorkoutID)
        XCTAssertEqual(merged.healthPlanLookupFailed, true)
    }
}

@MainActor
private final class WatchSchedulerSpy: AppleWorkoutScheduling {
    var isSupported = true
    var limit = 2
    var allowed = true
    var confirms = true
    var entries: [ScheduledWorkoutPlan] = []
    var holdAuthorization = false
    var authorizationStarted: (() -> Void)?
    var authorizationContinuation: CheckedContinuation<Bool, Never>?
    var requests = 0
    var writes = 0
    nonisolated deinit {}
    func authorize() async -> Bool {
        requests += 1
        if holdAuthorization {
            return await withCheckedContinuation { continuation in
                authorizationContinuation = continuation
                authorizationStarted?()
            }
        }
        return allowed
    }
    func isAuthorized() async -> Bool { allowed }
    func scheduled() async -> [ScheduledWorkoutPlan] { entries }
    func schedule(_ plan: WorkoutPlan, at date: DateComponents) async {
        writes += 1
        if confirms { entries.append(ScheduledWorkoutPlan(plan, date: date)) }
    }
    func remove(_ plan: WorkoutPlan, at date: DateComponents) async {
        entries.removeAll { $0.plan.id == plan.id && $0.date == date }
    }
}

extension AppleWorkoutTests {
    func testRepeatedSendAndEditReplaceOneScheduledItem() async throws {
        let spy = WatchSchedulerSpy()
        let service = AppleWorkoutService(scheduler: spy)
        var item = workout()
        try await service.send(item)
        try await service.send(item)
        XCTAssertEqual(spy.entries.count, 1)
        item.detail = "120 s recovery"
        item.scheduledDate = item.scheduledDate.addingTimeInterval(86400)
        await service.reconcile(workouts: [item])
        XCTAssertEqual(spy.entries.count, 1)
        XCTAssertEqual(spy.entries.first?.plan, try AppleWorkoutFactory.makePlan(for: item))
        XCTAssertEqual(spy.entries.first?.date.day, Calendar.current.component(.day, from: item.scheduledDate))
        XCTAssertEqual(spy.requests, 2, "Reconcile must not prompt")
    }

    func testRegeneratedOrCanceledPlanRemovesOldExportWithoutAddingNewItems() async throws {
        let spy = WatchSchedulerSpy()
        let service = AppleWorkoutService(scheduler: spy)
        try await service.send(workout())
        await service.reconcile(workouts: [workout()])
        XCTAssertTrue(spy.entries.isEmpty)
    }

    func testDenialUnsupportedCapacityAndUnconfirmedScheduling() async throws {
        let spy = WatchSchedulerSpy()
        let service = AppleWorkoutService(scheduler: spy)
        spy.allowed = false
        do { try await service.send(workout()); XCTFail("Expected denied") } catch {}
        XCTAssertEqual(spy.writes, 0)
        spy.allowed = true
        spy.isSupported = false
        do { try await service.send(workout()); XCTFail("Expected unsupported") } catch {}
        XCTAssertEqual(spy.writes, 0)
        spy.isSupported = true
        spy.limit = 0
        do { try await service.send(workout()); XCTFail("Expected capacity limit") } catch {}
        XCTAssertEqual(spy.writes, 0)
        spy.limit = 2
        spy.confirms = false
        do { try await service.send(workout()); XCTFail("Expected unconfirmed") } catch {}
    }

    func testFailedPlanAssociationDefersHeuristicCompletion() {
        var activity = makeActivity()
        activity.healthPlanLookupFailed = true
        var item = workout()
        item.scheduledDate = activity.startedAt
        XCTAssertNil(TrainingPlanRepository.bestWorkoutMatch(for: activity, in: [item]))
    }

    func testConsolidationPreservesIdentityAndDoesNotBridgeDistinctPlans() {
        var a = makeActivity()
        a.plannedWorkoutID = UUID()
        var unlabeled = a
        unlabeled.id = UUID()
        unlabeled.plannedWorkoutID = nil
        unlabeled.source = .runSmart
        var b = a
        b.id = UUID()
        b.plannedWorkoutID = UUID()
        b.startedAt = b.startedAt.addingTimeInterval(1)
        let groups = ActivityConsolidationService.groups(for: [a, unlabeled, b])
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(ActivityConsolidationService.canonicalRun(for: b, in: [a, unlabeled, b]).plannedWorkoutID, b.plannedWorkoutID)
        XCTAssertEqual(Set(groups.compactMap { $0.canonicalRun.plannedWorkoutID }), Set([a.plannedWorkoutID!, b.plannedWorkoutID!]))
    }
}

extension AppleWorkoutTests {
    func testMapperCarriesExactIdentityAndLookupFailure() {
        let identity = UUID()
        let snapshot = HealthKitWorkoutSnapshot(uuid: UUID(), startedAt: Date(), endedAt: Date(), duration: 1800,
            distanceMeters: 5000, averageHeartRateBPM: nil, routePoints: [], plannedWorkoutID: identity, planLookupFailed: true)
        let activity = HealthKitRecordedRunMapper.recordedRun(from: snapshot)
        XCTAssertEqual(activity.plannedWorkoutID, identity)
        XCTAssertEqual(activity.healthPlanLookupFailed, true)
    }

    func testLateRouteAndHeartRateEnrichOneStableRun() {
        let stored = makeActivity()
        var incoming = stored
        incoming.averageHeartRateBPM = 150
        incoming.routePoints = [RunRoutePoint(latitude: 32, longitude: 34, timestamp: stored.startedAt, horizontalAccuracy: 5)]
        let merged = HealthKitImportMerge.merge(incoming, stored: stored)
        XCTAssertEqual(merged.id, stored.id)
        XCTAssertEqual(merged.averageHeartRateBPM, 150)
        XCTAssertEqual(merged.routePoints.count, 1)
        let laterPoorRead = HealthKitImportMerge.merge(stored, stored: merged)
        XCTAssertEqual(laterPoorRead.routePoints.count, 1)
        XCTAssertEqual(laterPoorRead.averageHeartRateBPM, 150)
    }

    func testOldStoredRunWithoutNewFieldsStillDecodes() throws {
        let data = try JSONEncoder().encode(makeActivity())
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "plannedWorkoutID")
        object.removeValue(forKey: "healthPlanLookupFailed")
        let decoded = try JSONDecoder().decode(RecordedRun.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(decoded.plannedWorkoutID)
        XCTAssertNil(decoded.healthPlanLookupFailed)
    }
}

extension AppleWorkoutTests {
    func testRemovalQueuedDuringAuthorizationCannotLeaveStaleExport() async throws {
        let spy = WatchSchedulerSpy()
        spy.holdAuthorization = true
        let authorizing = expectation(description: "Authorizing")
        spy.authorizationStarted = { authorizing.fulfill() }
        let service = AppleWorkoutService(scheduler: spy)
        let item = workout()
        let send = Task { try await service.send(item) }
        await fulfillment(of: [authorizing], timeout: 3)
        let reconciling = expectation(description: "Reconciliation started")
        let removal = Task {
            reconciling.fulfill()
            await service.reconcile(workouts: [])
        }
        await fulfillment(of: [reconciling], timeout: 3)
        spy.authorizationContinuation?.resume(returning: true)
        try await send.value
        await removal.value
        XCTAssertTrue(spy.entries.isEmpty)
    }
}

extension AppleWorkoutTests {
    func testNonGregorianPhoneCalendarSchedulesTheActualGregorianDay() async throws {
        let spy = WatchSchedulerSpy()
        let service = AppleWorkoutService(scheduler: spy)
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = TimeZone(secondsFromGMT: 0)!
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = buddhist.timeZone
        let item = workout()
        try await service.send(item, calendar: buddhist)
        XCTAssertEqual(spy.entries.first?.date.year, gregorian.component(.year, from: item.scheduledDate))
        XCTAssertEqual(spy.entries.first?.date.month, gregorian.component(.month, from: item.scheduledDate))
        XCTAssertEqual(spy.entries.first?.date.day, gregorian.component(.day, from: item.scheduledDate))
    }
}

extension AppleWorkoutTests {
    func testUnchangedHealthImportDoesNotWriteButStillRetriesExactCompletion() {
        var stored = makeActivity()
        stored.plannedWorkoutID = UUID()
        stored.syncedAt = Date(timeIntervalSince1970: 1000)
        var incoming = stored
        incoming.syncedAt = Date(timeIntervalSince1970: 2000)
        var writes: [RecordedRun] = []
        let batch = HealthKitImportBatch.apply([incoming], existing: [stored], isHidden: { _ in false }, save: { writes.append($0) })
        XCTAssertTrue(writes.isEmpty)
        XCTAssertTrue(batch.refreshed.isEmpty)
        XCTAssertTrue(batch.imported.isEmpty)
        XCTAssertEqual(batch.retries.map(\.id), [stored.id])
    }

    func testLateHealthDataWritesOnceThenStopsRefreshing() {
        let stored = makeActivity()
        var late = stored
        late.averageHeartRateBPM = 151
        var writes: [RecordedRun] = []
        let first = HealthKitImportBatch.apply([late], existing: [stored], isHidden: { _ in false }, save: { writes.append($0) })
        XCTAssertEqual(writes.count, 1)
        XCTAssertEqual(first.refreshed.first?.averageHeartRateBPM, 151)
        let second = HealthKitImportBatch.apply([late], existing: writes, isHidden: { _ in false }, save: { writes.append($0) })
        XCTAssertTrue(second.refreshed.isEmpty)
        XCTAssertEqual(writes.count, 1)
    }

    func testRetryOnlySyncDoesNotUploadRematchOrGenerateReport() async {
        var retry = makeActivity()
        retry.plannedWorkoutID = UUID()
        let result = HealthKitImportResult(status: ConnectedDeviceStatus(provider: "HealthKit", state: .connected, permissions: []), runs: [], skippedDuplicates: 1, completionRetries: [retry])
        var uploads = 0
        var rematches = 0
        var reports = 0
        var completions = 0
        var planNotifications = 0
        let synced = await HealthKitImportProcessor.process(result,
            upload: { _ in uploads += 1; return 0 },
            complete: { _ in completions += 1; return true },
            completeNewRuns: { _ in XCTFail("No new run"); return [:] },
            processNewest: { _, _ in reports += 1 },
            refreshRuns: { rematches += 1 },
            notifyPlan: { planNotifications += 1 })
        XCTAssertNil(synced)
        XCTAssertEqual(completions, 1)
        XCTAssertEqual(planNotifications, 1)
        XCTAssertEqual(uploads, 0)
        XCTAssertEqual(rematches, 0)
        XCTAssertEqual(reports, 0)
    }
}

extension AppleWorkoutTests {
    func testRecoveredUnassociatedLookupReachesCompletionWithoutReplayingReport() async {
        let owner = UUID()
        var stored = makeActivity()
        stored.providerActivityID = UUID().uuidString
        stored.healthPlanLookupFailed = true
        stored.healthCompletionRecovery = HealthKitCompletionRecovery(ownerID: owner)
        var incoming = stored
        incoming.healthPlanLookupFailed = false
        incoming.healthCompletionRecovery = nil
        var saved: [RecordedRun] = []
        let batch = HealthKitImportBatch.apply([incoming], existing: [stored], completionOwnerID: owner,
                                               isHidden: { _ in false }, save: { saved.append($0) })
        XCTAssertEqual(batch.retries.map(\.id), [stored.id])
        XCTAssertTrue(batch.imported.isEmpty)
        let result = HealthKitImportResult(status: ConnectedDeviceStatus(provider: "HealthKit", state: .connected, permissions: []), runs: batch.imported, skippedDuplicates: batch.skipped, refreshedRuns: batch.refreshed, completionRetries: batch.retries)
        var completions = 0
        var reports = 0
        _ = await HealthKitImportProcessor.process(result,
            upload: { $0.count },
            complete: { _ in completions += 1; return true },
            completeNewRuns: { _ in XCTFail("No new run"); return [:] },
            processNewest: { _, _ in reports += 1 },
            refreshRuns: {}, notifyPlan: {})
        XCTAssertEqual(completions, 1)
        XCTAssertEqual(reports, 0)
        XCTAssertEqual(saved.count, 1)
    }

    func testDeferredHealthCompletionSurvivesBackendFailureAndPinsTarget() async throws {
        var run = makeActivity()
        run.providerActivityID = UUID().uuidString
        run.healthPlanLookupFailed = false
        let owner = UUID()
        run.healthCompletionRecovery = HealthKitCompletionRecovery(ownerID: owner)
        var item = workout()
        item.scheduledDate = run.startedAt
        item.distance = "5 km"
        var state = try XCTUnwrap(run.healthCompletionRecovery)
        var attempts: [UUID?] = []
        let failed = await HealthKitDeferredCompletion.process(run, ownerID: owner,
            loadWorkouts: { [item] },
            saveState: { expected, next in
                guard state == expected else { return false }
                state = next
                return true
            },
            complete: { exact in
                XCTAssertEqual(state.targetWorkoutID, item.id, "Persist the chosen ID before the backend write")
                attempts.append(exact.plannedWorkoutID)
                return false
            })
        XCTAssertFalse(failed)
        XCTAssertTrue(state.isPending)
        XCTAssertEqual(state.ownerID, owner)
        XCTAssertEqual(state.targetWorkoutID, item.id)
        run.healthCompletionRecovery = state
        let persisted = try JSONDecoder().decode(RecordedRun.self, from: JSONEncoder().encode(run))
        var raw = run
        raw.healthCompletionRecovery = nil
        let retry = HealthKitImportBatch.apply([raw], existing: [persisted], isHidden: { _ in false }, save: { _ in })
        let pending = try XCTUnwrap(retry.retries.first)
        XCTAssertEqual(pending.healthCompletionRecovery, state)
        let succeeded = await HealthKitDeferredCompletion.process(pending, ownerID: owner,
            loadWorkouts: { [item] },
            saveState: { expected, next in
                guard state == expected else { return false }
                state = next
                return true
            }, complete: { attempts.append($0.plannedWorkoutID); return true })
        XCTAssertTrue(succeeded)
        XCTAssertFalse(state.isPending)
        XCTAssertEqual(attempts.compactMap { $0 }, [item.id, item.id])
        run.healthCompletionRecovery = state
        let done = HealthKitImportBatch.apply([raw], existing: [run], isHidden: { _ in false }, save: { _ in })
        XCTAssertTrue(done.retries.isEmpty)
    }

    func testDeferredHealthCompletionDoesNotMatchReplacementOrReplayFinishedWork() async {
        var run = makeActivity()
        let originalID = UUID()
        let owner = UUID()
        var state = HealthKitCompletionRecovery(ownerID: owner, targetWorkoutID: originalID)
        run.healthCompletionRecovery = state
        let result = await HealthKitDeferredCompletion.process(run, ownerID: owner,
            loadWorkouts: { [self.workout()] },
            saveState: { _, next in state = next; return true },
            complete: { _ in XCTFail("Removed target must not fall back to a replacement"); return true })
        XCTAssertFalse(result)
        XCTAssertFalse(state.isPending)
        run.healthCompletionRecovery = state
        _ = await HealthKitDeferredCompletion.process(run, ownerID: owner,
            loadWorkouts: { XCTFail("Finished recovery must not fetch or rematch"); return [] },
            saveState: { _, _ in XCTFail("No replay"); return false }, complete: { _ in false })
    }

    func testDeferredHealthCompletionKeepsUnavailablePlanPendingAndRejectsOtherAccount() async {
        var run = makeActivity()
        let owner = UUID()
        var state = HealthKitCompletionRecovery(ownerID: owner)
        run.healthCompletionRecovery = state
        _ = await HealthKitDeferredCompletion.process(run, ownerID: owner,
            loadWorkouts: { nil }, saveState: { _, next in state = next; return true },
            complete: { _ in XCTFail("Unavailable plan is not a match"); return true })
        XCTAssertTrue(state.isPending)
        _ = await HealthKitDeferredCompletion.process(run, ownerID: UUID(),
            loadWorkouts: { XCTFail("Wrong account must not fetch"); return [] },
            saveState: { _, _ in XCTFail("Wrong account must not write"); return false }, complete: { _ in false })
    }

    func testDeferredHealthCompletionStopsForCompletedTargetOrConfirmedNoMatch() async {
        let owner = UUID()
        var completed = workout(complete: true)
        completed.scheduledDate = Date()
        var unrelated = workout()
        unrelated.scheduledDate = Date().addingTimeInterval(-30 * 86_400)
        for target in [completed.id, nil] as [UUID?] {
            var run = makeActivity()
            var state = HealthKitCompletionRecovery(ownerID: owner, targetWorkoutID: target)
            run.healthCompletionRecovery = state
            _ = await HealthKitDeferredCompletion.process(run, ownerID: owner,
                loadWorkouts: { target == nil ? [unrelated] : [completed] },
                saveState: { _, next in state = next; return true },
                complete: { _ in XCTFail("Completed or unmatched items must not write completion"); return true })
            XCTAssertFalse(state.isPending)
        }
    }

    func testDeferredHealthCompletionAbortsWhenTargetCannotBePersisted() async {
        var run = makeActivity()
        let owner = UUID()
        run.healthCompletionRecovery = HealthKitCompletionRecovery(ownerID: owner)
        var item = workout()
        item.scheduledDate = run.startedAt
        item.distance = "5 km"
        _ = await HealthKitDeferredCompletion.process(run, ownerID: owner,
            loadWorkouts: { [item] }, saveState: { _, _ in false },
            complete: { _ in XCTFail("No write after concurrent state change, hide, deletion or account switch"); return true })
    }

    func testUnchangedUnassociatedRunsDoNotCreateDeferredCompletion() {
        let run = makeActivity()
        let batch = HealthKitImportBatch.apply([run], existing: [run], isHidden: { _ in false }, save: { _ in XCTFail("Unchanged") })
        XCTAssertTrue(batch.retries.isEmpty)
    }

    /// Account A imports a run whose plan lookup fails, signs out (local runs survive), and
    /// account B's sync resolves the lookup. Only A may complete it.
    func testFailedLookupRecoveryStaysWithTheAccountThatImportedIt() async throws {
        let accountA = UUID()
        let accountB = UUID()
        var raw = makeActivity()
        raw.providerActivityID = UUID().uuidString
        raw.healthPlanLookupFailed = true
        var firstSave: RecordedRun?
        _ = HealthKitImportBatch.apply([raw], existing: [], completionOwnerID: accountA,
            isHidden: { _ in false }, save: { firstSave = $0 })
        let stored = try XCTUnwrap(firstSave)
        XCTAssertEqual(stored.healthCompletionRecovery?.ownerID, accountA, "Bind the owner at the first failed import")

        var resolved = raw
        resolved.healthPlanLookupFailed = false
        var secondSave: RecordedRun?
        let batch = HealthKitImportBatch.apply([resolved], existing: [stored], completionOwnerID: accountB,
            isHidden: { _ in false }, save: { secondSave = $0 })
        XCTAssertEqual(try XCTUnwrap(secondSave).healthCompletionRecovery?.ownerID, accountA, "B's sync must not take ownership")
        let retry = try XCTUnwrap(batch.retries.first)

        var item = workout()
        item.scheduledDate = retry.startedAt
        item.distance = "5 km"
        let rejected = await HealthKitDeferredCompletion.process(retry, ownerID: accountB,
            loadWorkouts: { XCTFail("Another account must not fetch"); return [item] },
            saveState: { _, _ in XCTFail("Another account must not write"); return false },
            complete: { _ in XCTFail("Another account must not complete"); return true })
        XCTAssertFalse(rejected)

        var state = try XCTUnwrap(retry.healthCompletionRecovery)
        let accepted = await HealthKitDeferredCompletion.process(retry, ownerID: accountA,
            loadWorkouts: { [item] },
            saveState: { expected, next in
                guard state == expected else { return false }
                state = next
                return true
            },
            complete: { $0.plannedWorkoutID == item.id })
        XCTAssertTrue(accepted)
        XCTAssertFalse(state.isPending)
    }

    func testOwnerlessFailedLookupIsNeverAdoptedByTheResolvingAccount() async {
        var stored = makeActivity()
        stored.providerActivityID = UUID().uuidString
        stored.healthPlanLookupFailed = true
        var resolved = stored
        resolved.healthPlanLookupFailed = false
        var persisted: RecordedRun?
        let batch = HealthKitImportBatch.apply([resolved], existing: [stored], completionOwnerID: UUID(),
            isHidden: { _ in false }, save: { persisted = $0 })
        XCTAssertNil(persisted?.healthCompletionRecovery, "Unknown origin gets no heuristic recovery")
        XCTAssertTrue(batch.retries.isEmpty)

        var legacy = makeActivity()
        legacy.healthCompletionRecovery = HealthKitCompletionRecovery(ownerID: nil)
        let adopted = await HealthKitDeferredCompletion.process(legacy, ownerID: UUID(),
            loadWorkouts: { XCTFail("Ownerless recovery must not fetch"); return [] },
            saveState: { _, _ in XCTFail("Ownerless recovery must not bind"); return false },
            complete: { _ in XCTFail("Ownerless recovery must not complete"); return true })
        XCTAssertFalse(adopted)
    }

    func testFailedLookupImportedWhileSignedOutHasNoOwner() throws {
        var raw = makeActivity()
        raw.providerActivityID = UUID().uuidString
        raw.healthPlanLookupFailed = true
        var saved: RecordedRun?
        _ = HealthKitImportBatch.apply([raw], existing: [], completionOwnerID: nil,
            isHidden: { _ in false }, save: { saved = $0 })
        XCTAssertNil(try XCTUnwrap(saved).healthCompletionRecovery)
    }

    func testEmptyPlanKeepsDeferredCompletionPending() async {
        let owner = UUID()
        var run = makeActivity()
        var state = HealthKitCompletionRecovery(ownerID: owner)
        run.healthCompletionRecovery = state
        let result = await HealthKitDeferredCompletion.process(run, ownerID: owner,
            loadWorkouts: { [] },
            saveState: { _, next in state = next; return true },
            complete: { _ in XCTFail("Nothing to complete"); return true })
        XCTAssertFalse(result)
        XCTAssertTrue(state.isPending, "A plan still saving its workouts is not a confirmed no-match")
    }

    func testUnchangedRouteKeepsStoredPointIDsAndRouteMatch() {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        let points = (0..<3).map { index in
            RunRoutePoint(latitude: 32.08 + Double(index) * 0.001, longitude: 34.78, timestamp: start.addingTimeInterval(Double(index) * 10),
                          horizontalAccuracy: 5, altitude: 12, startsNewSegment: index == 0)
        }
        var stored = makeActivity()
        stored.providerActivityID = UUID().uuidString
        stored.routePoints = points
        stored.routeMatchResult = RouteMatchResult(routeID: UUID(), candidateRouteID: UUID(), confidence: .matched,
            distanceDeltaMeters: 20, startDeltaMeters: 10, endDeltaMeters: 10, shapeSimilarity: 0.95, isReversed: false)
        var incoming = stored
        incoming.routeMatchResult = nil
        incoming.routePoints = points.map { point in
            var reread = point
            reread.id = UUID()
            return reread
        }
        XCTAssertEqual(HealthKitImportMerge.merge(incoming, stored: stored), stored)
        let batch = HealthKitImportBatch.apply([incoming], existing: [stored], isHidden: { _ in false },
            save: { _ in XCTFail("An unchanged route is not a refresh") })
        XCTAssertTrue(batch.refreshed.isEmpty)
    }

    func testRecoveryStoreRejectsNewExactIdentityAndPreservesFinishedState() throws {
        let defaults = UserDefaults.standard
        let previous = defaults.data(forKey: RunSmartLocalStore.shared.storageKey("runsmart.runs"))
        defer { defaults.set(previous, forKey: RunSmartLocalStore.shared.storageKey("runsmart.runs")) }
        let store = RunSmartLocalStore.shared
        var run = makeActivity()
        run.providerActivityID = UUID().uuidString
        let pending = HealthKitCompletionRecovery(ownerID: UUID())
        run.healthCompletionRecovery = pending
        store.saveRun(run)
        var exact = run
        exact.plannedWorkoutID = UUID()
        store.stageHealthImport(exact)
        var pinned = pending
        pinned.targetWorkoutID = UUID()
        XCTAssertFalse(store.updateHealthCompletionRecovery(run, expected: pending, next: pinned), "A newly discovered exact Health identity overrides stale heuristic recovery")
        XCTAssertEqual(store.loadRuns().first { $0.id == run.id }?.plannedWorkoutID, exact.plannedWorkoutID)
        // Use a separate ordinary Health run to exercise stale saves and upload confirmation.
        var ordinary = makeActivity()
        ordinary.providerActivityID = UUID().uuidString
        ordinary.healthCompletionRecovery = pinned
        ordinary.healthUploadPending = true
        store.saveRun(ordinary)
        var finished = pinned
        finished.isPending = false
        XCTAssertTrue(store.updateHealthCompletionRecovery(ordinary, expected: pinned, next: finished))
        store.saveRunKeepingLocalEdits(ordinary)
        store.stageHealthImport(ordinary)
        store.markRunSynced(ordinary)
        let saved = try XCTUnwrap(store.loadRuns().first { $0.id == ordinary.id })
        XCTAssertEqual(saved.healthCompletionRecovery, finished)
        XCTAssertEqual(saved.healthUploadPending, false)
    }

    func testHiddenAndUnresolvedHealthRunsDoNotRetryCompletion() {
        var stored = makeActivity()
        stored.plannedWorkoutID = UUID()
        var writes = 0
        let hidden = HealthKitImportBatch.apply([stored], existing: [stored], isHidden: { _ in true }, save: { _ in writes += 1 })
        XCTAssertTrue(hidden.retries.isEmpty)
        var unresolved = stored
        unresolved.healthPlanLookupFailed = true
        let failed = HealthKitImportBatch.apply([unresolved], existing: [stored], isHidden: { _ in false }, save: { _ in writes += 1 })
        XCTAssertTrue(failed.retries.isEmpty)
        XCTAssertEqual(writes, 1, "Persist failed association state, but never complete from it")
    }

    func testFailedRetryOnlySyncHasNoImportOrPlanSideEffects() async {
        var retry = makeActivity()
        retry.plannedWorkoutID = UUID()
        let result = HealthKitImportResult(status: ConnectedDeviceStatus(provider: "HealthKit", state: .connected, permissions: []), runs: [], skippedDuplicates: 1, completionRetries: [retry])
        var sideEffects = 0
        var attempts = 0
        _ = await HealthKitImportProcessor.process(result,
            upload: { _ in sideEffects += 1; return 0 },
            complete: { _ in attempts += 1; return false },
            completeNewRuns: { _ in XCTFail("No new run"); return [:] },
            processNewest: { _, _ in sideEffects += 1 },
            refreshRuns: { sideEffects += 1 },
            notifyPlan: { sideEffects += 1 })
        XCTAssertEqual(attempts, 1)
        XCTAssertEqual(sideEffects, 0)
    }
}

extension AppleWorkoutTests {
    func testUnchangedRawHealthSnapshotKeepsLocalRouteMatchAndConsolidation() {
        var stored = makeActivity()
        stored.consolidatedActivityID = "health-group"
        stored.routeMatchResult = RouteMatchingService.exactMatch(routeID: UUID())
        var raw = stored
        raw.consolidatedActivityID = nil
        raw.routeMatchResult = nil
        var writes = 0
        let batch = HealthKitImportBatch.apply([raw], existing: [stored], isHidden: { _ in false }, save: { _ in writes += 1 })
        XCTAssertEqual(writes, 0)
        XCTAssertTrue(batch.refreshed.isEmpty)
        raw.distanceMeters += 100
        let changed = HealthKitImportMerge.merge(raw, stored: stored)
        XCTAssertNil(changed.routeMatchResult, "Provider geometry/distance changes must be rematched")
        XCTAssertEqual(changed.consolidatedActivityID, stored.consolidatedActivityID)
    }
}

extension AppleWorkoutTests {
    func testFailedUploadRetriesUnchangedHealthRunWithoutRematch() async {
        let raw = makeActivity()
        var saved: [RecordedRun] = []
        let first = HealthKitImportBatch.apply([raw], existing: [], isHidden: { _ in false }, save: { saved.append($0) })
        XCTAssertEqual(first.imported.first?.healthUploadPending, true)
        // A rejected upload leaves the persisted pending flag intact.
        let next = HealthKitImportBatch.apply([raw], existing: saved, isHidden: { _ in false }, save: { _ in XCTFail("Unchanged run must not be saved again") })
        XCTAssertTrue(next.refreshed.isEmpty)
        XCTAssertEqual(next.uploadRetries.map(\.id), [raw.id])
        let result = HealthKitImportResult(status: ConnectedDeviceStatus(provider: "HealthKit", state: .connected, permissions: []), runs: [], skippedDuplicates: 1, uploadRetries: next.uploadRetries)
        var uploaded: [RecordedRun] = []
        let count = await HealthKitImportProcessor.process(result,
            upload: { uploaded = $0; return 1 },
            complete: { _ in XCTFail("No plan identity"); return false },
            completeNewRuns: { _ in XCTFail("No new run"); return [:] },
            processNewest: { _, _ in XCTFail("No new run") },
            refreshRuns: { XCTFail("Upload-only retry must not rematch") },
            notifyPlan: { XCTFail("No completion") })
        XCTAssertEqual(count, 1)
        XCTAssertEqual(uploaded.map(\.id), [raw.id])
        var confirmed = saved[0]
        confirmed.healthUploadPending = false
        let afterSuccess = HealthKitImportBatch.apply([raw], existing: [confirmed], isHidden: { _ in false }, save: { _ in XCTFail("Confirmed unchanged run") })
        XCTAssertTrue(afterSuccess.uploadRetries.isEmpty)
    }
}

extension AppleWorkoutTests {
    func testOldUploadCannotConfirmNewerProviderDataButAllowsLocalEdits() {
        let uploaded = makeActivity()
        var current = uploaded
        current.notes = "Edited during upload"
        current.routeMatchResult = RouteMatchingService.exactMatch(routeID: UUID())
        XCTAssertTrue(HealthKitImportMerge.uploadConfirms(uploaded, stored: current))
        current.averageHeartRateBPM = 151
        XCTAssertFalse(HealthKitImportMerge.uploadConfirms(uploaded, stored: current))
    }
}

extension AppleWorkoutTests {
    func testPersistedEnrichmentRearmsUploadAndOnlyMatchingConfirmationClearsIt() throws {
        let defaults = UserDefaults.standard
        let previous = defaults.data(forKey: RunSmartLocalStore.shared.storageKey("runsmart.runs"))
        defer { defaults.set(previous, forKey: RunSmartLocalStore.shared.storageKey("runsmart.runs")) }
        let store = RunSmartLocalStore.shared
        var old = makeActivity()
        old.providerActivityID = UUID().uuidString
        old.healthUploadPending = false
        store.saveRun(old)
        var enriched = old
        enriched.averageHeartRateBPM = 151
        enriched.healthUploadPending = true
        store.stageHealthImport(enriched)
        XCTAssertEqual(store.loadRuns().first { $0.id == old.id }?.healthUploadPending, true)
        store.markRunSynced(old)
        XCTAssertEqual(store.loadRuns().first { $0.id == old.id }?.healthUploadPending, true, "Stale upload must not clear a newer payload")
        store.markRunSynced(enriched)
        XCTAssertEqual(store.loadRuns().first { $0.id == old.id }?.healthUploadPending, false)
        store.saveRunKeepingLocalEdits(enriched) // processNewest may still hold the pre-upload copy.
        XCTAssertEqual(store.loadRuns().first { $0.id == old.id }?.healthUploadPending, false)
    }
}

extension AppleWorkoutTests {
    func testFractionalHealthTimestampsMatchStoredWholeSecondPrecision() throws {
        var stored = makeActivity()
        stored.routePoints = [RunRoutePoint(latitude: 32, longitude: 34, timestamp: stored.startedAt, horizontalAccuracy: 5)]
        stored.routeMatchResult = RouteMatchingService.exactMatch(routeID: UUID())
        var raw = stored
        raw.startedAt = raw.startedAt.addingTimeInterval(0.456)
        raw.endedAt = raw.endedAt.addingTimeInterval(0.789)
        raw.routePoints[0].timestamp = raw.routePoints[0].timestamp.addingTimeInterval(0.123)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let persisted = try decoder.decode(RecordedRun.self, from: encoder.encode(raw))
        raw.routeMatchResult = nil
        let batch = HealthKitImportBatch.apply([raw], existing: [persisted], isHidden: { _ in false }, save: { _ in XCTFail("Timestamp representation is not new data") })
        XCTAssertTrue(batch.refreshed.isEmpty)
        XCTAssertTrue(HealthKitImportMerge.uploadConfirms(raw, stored: persisted))
    }
}
