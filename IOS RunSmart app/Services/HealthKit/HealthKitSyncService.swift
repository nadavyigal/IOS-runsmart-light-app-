import Foundation
import CoreLocation
#if canImport(HealthKit)
import HealthKit
import WorkoutKit
#endif

struct HealthKitDailySnapshot: Codable, Hashable {
    var date: Date
    var steps: Int?
    var restingHeartRateBPM: Int?
    var hrvMilliseconds: Double?
    var hrvSource: HRVSource
    var sleepSeconds: TimeInterval?
    var activeEnergyKilocalories: Double?

    init(
        date: Date,
        steps: Int?,
        restingHeartRateBPM: Int?,
        hrvMilliseconds: Double?,
        hrvSource: HRVSource = .unknown,
        sleepSeconds: TimeInterval?,
        activeEnergyKilocalories: Double?
    ) {
        self.date = date
        self.steps = steps
        self.restingHeartRateBPM = restingHeartRateBPM
        self.hrvMilliseconds = hrvMilliseconds
        self.hrvSource = hrvSource
        self.sleepSeconds = sleepSeconds
        self.activeEnergyKilocalories = activeEnergyKilocalories
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        date = try container.decode(Date.self, forKey: .date)
        steps = try container.decodeIfPresent(Int.self, forKey: .steps)
        restingHeartRateBPM = try container.decodeIfPresent(Int.self, forKey: .restingHeartRateBPM)
        hrvMilliseconds = try container.decodeIfPresent(Double.self, forKey: .hrvMilliseconds)
        hrvSource = try container.decodeIfPresent(HRVSource.self, forKey: .hrvSource) ?? .unknown
        sleepSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .sleepSeconds)
        activeEnergyKilocalories = try container.decodeIfPresent(Double.self, forKey: .activeEnergyKilocalories)
    }
}

struct HealthKitImportResult {
    var status: ConnectedDeviceStatus
    var runs: [RecordedRun]
    var wellness: HealthKitDailySnapshot?
    var skippedDuplicates: Int
    var refreshedRuns: [RecordedRun] = []
    var completionRetries: [RecordedRun] = []
    var uploadRetries: [RecordedRun] = []
    /// Local runs hidden because their workout was deleted in Apple Health.
    var hiddenDeletedCount: Int = 0
}

/// Who started a HealthKit import. Background imports never prompt for permission
/// and never run the first (long) import; that waits for the app to be open.
enum HealthKitImportTrigger: String {
    case manual
    case background
}

/// Separates changed data from completion retry eligibility. An unchanged Health read is not a refresh.
struct HealthKitImportBatch {
    var imported: [RecordedRun] = []
    var refreshed: [RecordedRun] = []
    var retries: [RecordedRun] = []
    var uploadRetries: [RecordedRun] = []
    var skipped = 0

    static func apply(_ runs: [RecordedRun], existing: [RecordedRun], completionOwnerID: UUID? = nil, isHidden: (RecordedRun) -> Bool,
                      save: (RecordedRun) -> Void) -> Self {
        var batch = Self()
        for run in runs {
            guard !isHidden(run) else { batch.skipped += 1; continue }
            if let stored = existing.first(where: { $0.source == .healthKit && $0.providerActivityID == run.providerActivityID }) {
                // Recovery ownership is bound at the first failed import, never here. A stored
                // failed-lookup run without a recovery owner came from an unknown account (signed
                // out, or written before ownership existed); the account resolving the lookup now
                // may not be the one that ran it, so it gets no heuristic completion.
                var merged = HealthKitImportMerge.merge(run, stored: stored)
                if merged != stored {
                    merged.healthUploadPending = true
                    merged.healthUploadOwnerID = completionOwnerID
                    save(merged)
                    batch.refreshed.append(merged)
                } else if merged.healthUploadPending == true {
                    batch.uploadRetries.append(merged)
                }
                // Retry exact identity or persisted deferred work, never every unassociated run.
                if merged.healthPlanLookupFailed != true,
                   merged.plannedWorkoutID != nil || merged.healthCompletionRecovery?.isPending == true {
                    batch.retries.append(merged)
                }
                batch.skipped += 1
            } else {
                var pending = run
                pending.healthUploadPending = true
                pending.healthUploadOwnerID = completionOwnerID
                // Persist the originating account with the failed lookup, so a later sync under
                // another account cannot claim this run. Completion still waits for the lookup.
                if pending.healthPlanLookupFailed == true, pending.healthCompletionRecovery == nil,
                   let completionOwnerID {
                    pending.healthCompletionRecovery = HealthKitCompletionRecovery(ownerID: completionOwnerID)
                }
                save(pending)
                batch.imported.append(pending)
            }
        }
        return batch
    }

    /// Local work still waiting from earlier imports. The anchor has moved past those workouts,
    /// so a Health read alone would never return them again. The device store outlives sign-out,
    /// so only work the signed-in account staged is taken; another account's waits for that account.
    mutating func addStoredPendingWork(_ stored: [RecordedRun], ownerID: UUID?, isHidden: (RecordedRun) -> Bool) {
        guard let ownerID else { return }
        let uploading = Set((imported + refreshed + uploadRetries).compactMap(\.providerActivityID))
        let completing = Set(retries.compactMap(\.providerActivityID))
        for run in stored where run.source == .healthKit && !isHidden(run) {
            guard let id = run.providerActivityID else { continue }
            if run.healthUploadPending == true, run.healthUploadOwnerID == ownerID, !uploading.contains(id) {
                uploadRetries.append(run)
            }
            if run.healthPlanLookupFailed != true, let recovery = run.healthCompletionRecovery,
               recovery.isPending, recovery.ownerID == ownerID, !completing.contains(id) {
                retries.append(run)
            }
        }
    }

    /// Health workouts whose plan lookup failed for this account. The anchor has moved past them,
    /// so they are read again by id until the lookup succeeds, at any age. Newest first, capped.
    static func lookupRetryIDs(_ stored: [RecordedRun], ownerID: UUID?, isHidden: (RecordedRun) -> Bool,
                               limit: Int = 20) -> [UUID] {
        guard let ownerID else { return [] }
        return stored
            .filter { run in
                run.source == .healthKit && run.healthPlanLookupFailed == true
                    && run.healthCompletionRecovery?.ownerID == ownerID && !isHidden(run)
            }
            .sorted { $0.startedAt > $1.startedAt }
            .prefix(limit)
            .compactMap { $0.providerActivityID.flatMap(UUID.init(uuidString:)) }
    }
}

/// Recover only the failed-lookup transition. Persist account and target before writing; a
/// transient failure keeps the same target, including across relaunch and concurrent syncs.
enum HealthKitDeferredCompletion {
    static func process(_ run: RecordedRun, ownerID: UUID,
                        loadWorkouts: () async -> [WorkoutSummary]?,
                        saveState: (HealthKitCompletionRecovery, HealthKitCompletionRecovery) -> Bool,
                        complete: (RecordedRun) async -> Bool) async -> Bool {
        // Only the account recorded at the first failed import may complete. An ownerless
        // recovery is never adopted by whoever happens to be signed in.
        guard run.plannedWorkoutID == nil, run.healthPlanLookupFailed != true,
              let state = run.healthCompletionRecovery, state.isPending,
              let owner = state.ownerID, owner == ownerID else { return false }
        // nil means unavailable, not a successful empty plan. Retain pending work.
        guard let workouts = await loadWorkouts() else { return false }
        // An empty list can be a plan caught between saving itself and saving its workouts.
        // It does not confirm a no-match, so stay pending and retry on the next sync.
        guard !workouts.isEmpty else { return false }
        var matchRun = run
        matchRun.plannedWorkoutID = state.targetWorkoutID
        guard let match = TrainingPlanRepository.bestWorkoutMatch(for: matchRun, in: workouts) else {
            var finished = state
            finished.isPending = false
            _ = saveState(state, finished)
            return false
        }
        var pinned = state
        pinned.targetWorkoutID = match.id
        // This compare-and-set also rechecks ownership, visibility and deletion after await.
        guard saveState(state, pinned) else { return false }
        matchRun.plannedWorkoutID = match.id
        guard await complete(matchRun) else { return false }
        var finished = pinned
        finished.isPending = false
        _ = saveState(pinned, finished)
        return true
    }
}

/// Runs import side effects only for changed data; retry-only syncs can update the plan independently.
enum HealthKitImportProcessor {
    static func process(_ result: HealthKitImportResult,
                        upload: ([RecordedRun]) async -> Int,
                        complete: (RecordedRun) async -> Bool,
                        completeNewRuns: ([RecordedRun]) async -> [RunSourceKey: WorkoutSummary],
                        processNewest: (RecordedRun, WorkoutSummary?) async -> Void,
                        refreshRuns: () async -> Void,
                        notifyPlan: () async -> Void) async -> Int? {
        let changed = result.runs + result.refreshedRuns
        let newRuns = ActivityConsolidationService.consolidatedRuns(result.runs).sorted { $0.startedAt < $1.startedAt }
        var synced: Int?
        var completed = false
        let uploads = changed + result.uploadRetries
        if !uploads.isEmpty { synced = await upload(uploads) }
        if !changed.isEmpty {
            if let newest = newRuns.last {
                let matches = await completeNewRuns(newRuns)
                await processNewest(newest, matches[newest.runSourceKey])
            }
            await refreshRuns()
        }
        for run in result.completionRetries {
            if await complete(run) { completed = true }
        }
        if !changed.isEmpty || completed { await notifyPlan() }
        return synced
    }
}

struct HealthKitWorkoutSnapshot {
    var uuid: UUID
    var startedAt: Date
    var endedAt: Date
    var duration: TimeInterval
    var distanceMeters: Double?
    var averageHeartRateBPM: Int?
    var routePoints: [RunRoutePoint]
    var plannedWorkoutID: UUID? = nil
    var planLookupFailed: Bool = false
    /// `workout.sourceRevision.source.bundleIdentifier`. Local and analytics only.
    var sourceBundleID: String? = nil
}

enum HealthKitRecordedRunMapper {
    static func recordedRun(from snapshot: HealthKitWorkoutSnapshot, syncedAt: Date = Date()) -> RecordedRun {
        let distance = max(0, snapshot.distanceMeters ?? 0)
        let movingTime = max(0, snapshot.duration)
        return RecordedRun(
            plannedWorkoutID: snapshot.plannedWorkoutID,
            healthPlanLookupFailed: snapshot.planLookupFailed,
            id: stableUUID(for: snapshot.uuid.uuidString),
            providerActivityID: snapshot.uuid.uuidString,
            source: .healthKit,
            startedAt: snapshot.startedAt,
            endedAt: snapshot.endedAt,
            distanceMeters: distance,
            movingTimeSeconds: movingTime,
            averagePaceSecondsPerKm: distance > 0 ? movingTime / (distance / 1_000) : 0,
            averageHeartRateBPM: snapshot.averageHeartRateBPM,
            routePoints: snapshot.routePoints,
            syncedAt: syncedAt,
            healthSourceBundleID: snapshot.sourceBundleID,
            healthSourceApp: snapshot.sourceBundleID.map { HealthKitSourceApp.classify(bundleIdentifier: $0) }
        )
    }

    static func stableUUID(for providerID: String) -> UUID {
        var hash = FNV1a64.offset
        for byte in providerID.utf8 {
            hash ^= UInt64(byte)
            hash &*= FNV1a64.prime
        }

        let high = hash
        var low = FNV1a64.offset
        for byte in String(providerID.reversed()).utf8 {
            low ^= UInt64(byte)
            low &*= FNV1a64.prime
        }

        let bytes: [UInt8] = [
            UInt8((high >> 56) & 0xff),
            UInt8((high >> 48) & 0xff),
            UInt8((high >> 40) & 0xff),
            UInt8((high >> 32) & 0xff),
            UInt8((high >> 24) & 0xff),
            UInt8((high >> 16) & 0xff),
            UInt8((high >> 8) & 0xff),
            UInt8(high & 0xff),
            UInt8((low >> 56) & 0xff),
            UInt8((low >> 48) & 0xff),
            UInt8((low >> 40) & 0xff),
            UInt8((low >> 32) & 0xff),
            UInt8((low >> 24) & 0xff),
            UInt8((low >> 16) & 0xff),
            UInt8((low >> 8) & 0xff),
            UInt8(low & 0xff)
        ]
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    private enum FNV1a64 {
        static let offset: UInt64 = 0xcbf29ce484222325
        static let prime: UInt64 = 0x100000001b3
    }
}

enum HealthKitImportMerge {
    /// A slow upload must not clear a newer pending payload. Local notes/route matches are not
    /// part of the backend run insert; these provider-owned values are.
    static func uploadConfirms(_ uploaded: RecordedRun, stored: RecordedRun) -> Bool {
        persistedDate(uploaded.startedAt) == persistedDate(stored.startedAt) && uploaded.distanceMeters == stored.distanceMeters &&
        uploaded.movingTimeSeconds == stored.movingTimeSeconds &&
        uploaded.averagePaceSecondsPerKm == stored.averagePaceSecondsPerKm &&
        uploaded.averageHeartRateBPM == stored.averageHeartRateBPM
    }

    static func merge(_ incoming: RecordedRun, stored: RecordedRun) -> RecordedRun {
        var result = incoming.keepingLocalFields(from: stored)
        // RunSmartLocalStore's ISO8601 encoding stores whole seconds. Raw Health timestamps
        // can include fractions; compare at the persisted precision to avoid false refreshes.
        result.startedAt = persistedDate(result.startedAt)
        result.endedAt = persistedDate(result.endedAt)
        result.routePoints = result.routePoints.map { point in
            var normalized = point
            normalized.timestamp = persistedDate(point.timestamp)
            return normalized
        }
        if result.routePoints.count < stored.routePoints.count { result.routePoints = stored.routePoints }
        // Every Health read mints new point IDs. Keep the stored IDs when the geometry is the
        // same, or an unchanged route looks like a refresh and re-uploads on every sync.
        if sameGeometry(result.routePoints, stored.routePoints) { result.routePoints = stored.routePoints }
        result.averageHeartRateBPM = incoming.averageHeartRateBPM ?? stored.averageHeartRateBPM
        result.syncedAt = stored.syncedAt
        result.consolidatedActivityID = stored.consolidatedActivityID
        // These fields are derived locally, absent in a raw Health snapshot. Preserve the route
        // match only while its geometry and distance inputs remain unchanged.
        if result.routePoints == stored.routePoints, result.distanceMeters == stored.distanceMeters {
            result.routeMatchResult = stored.routeMatchResult
        }
        return result
    }

    private static func persistedDate(_ date: Date) -> Date {
        Date(timeIntervalSince1970: floor(date.timeIntervalSince1970))
    }

    /// Point-by-point equality on everything except the locally minted `id`.
    private static func sameGeometry(_ lhs: [RunRoutePoint], _ rhs: [RunRoutePoint]) -> Bool {
        lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { a, b in
            a.latitude == b.latitude && a.longitude == b.longitude && a.timestamp == b.timestamp &&
            a.horizontalAccuracy == b.horizontalAccuracy && a.altitude == b.altitude &&
            a.startsNewSegment == b.startsNewSegment
        }
    }
}

/// Whether to write a workout to Health, given what the duplicate check found.
enum HealthKitSavePolicy {
    /// Write only when Health is known not to hold this run. A failed query (nil) writes nothing:
    /// a duplicate workout in Health is worse than a run that is missing there.
    static func shouldWrite(alreadySaved: Bool?) -> Bool {
        alreadySaved == false
    }

    static func canExport(
        isOwnerCurrent: () -> Bool,
        shouldPrompt: () async -> Bool,
        requestPermission: () async -> Void,
        isAlreadySaved: () async -> Bool?
    ) async -> Bool {
        guard isOwnerCurrent() else { return false }
        let needsPrompt = await shouldPrompt()
        guard isOwnerCurrent() else { return false }
        if needsPrompt { await requestPermission() }
        guard isOwnerCurrent() else { return false }
        let alreadySaved = await isAlreadySaved()
        return isOwnerCurrent() && shouldWrite(alreadySaved: alreadySaved)
    }
}

/// Identity metadata is required for safe duplicate detection and reimport. A builder whose
/// collection or metadata step fails is discarded before optional samples or finish can run.
enum HealthKitWorkoutPreparation {
    static func run(
        beginCollection: () async throws -> Void,
        addMetadata: () async throws -> Void,
        discard: () -> Void
    ) async throws {
        do {
            try await beginCollection()
            try await addMetadata()
        } catch {
            discard()
            throw error
        }
    }
}

/// Lets one Health save per run id run at a time. A second save for the same run waits for the first,
/// then its duplicate check sees the first one's workout.
actor HealthKitSaveGate {
    static let shared = HealthKitSaveGate()

    private var running: Set<UUID> = []
    private var waiters: [UUID: [CheckedContinuation<Void, Never>]] = [:]

    func acquire(_ id: UUID) async {
        if running.contains(id) {
            await withCheckedContinuation { continuation in
                waiters[id, default: []].append(continuation)
            }
            // The previous holder handed its place over in `release`; `running` still contains the id.
        } else {
            running.insert(id)
        }
    }

    func release(_ id: UUID) {
        if var queue = waiters[id], !queue.isEmpty {
            let next = queue.removeFirst()
            waiters[id] = queue.isEmpty ? nil : queue
            next.resume()
        } else {
            running.remove(id)
        }
    }
}

struct HealthKitSyncService {
    static let providerName = "HealthKit"

    // Attribution policy: data read from HealthKit is attributed to "Apple Health" — its proximate
    // source — regardless of the originating device. "Garmin" attribution is reserved for data
    // obtained through the Garmin Connect API, so we never imply a Garmin API relationship for data
    // a user happened to sync into Apple Health. (Decision 2026-06-22; see Garmin brand guidelines.)

    func requestAccess() async -> ConnectedDeviceStatus {
#if canImport(HealthKit)
        guard HKHealthStore.isHealthDataAvailable() else {
            return unavailableStatus(message: "Health data is not available on this device.")
        }

        let store = HKHealthStore()
        let shouldTrackPrompt: Bool
        do {
            shouldTrackPrompt = try await authorizationRequestStatus(for: store) == .shouldRequest
        } catch {
            // The authorization request still runs when the preflight lookup
            // fails. Keep the attempt observable rather than silently dropping
            // the only signal for a prompt that may still appear.
            shouldTrackPrompt = true
        }
        if shouldTrackPrompt {
            Analytics.trackPermissionRequested(kind: "healthkit")
        }
        do {
            try await store.requestAuthorization(toShare: shareTypes, read: readTypes)
            let authorization = store.authorizationStatus(for: workoutType)
            if shouldTrackPrompt {
                Analytics.trackPermissionOutcome(
                    kind: "healthkit",
                    outcome: Self.permissionOutcome(for: authorization)
                )
            }
            // Sharing status says nothing about read access. Read-only usage is supported.
            return ConnectedDeviceStatus(
                provider: Self.providerName,
                state: .connected,
                lastSuccessfulSync: nil,
                permissions: [],
                message: "Health permission request finished. Sync to check for available running data. Read access is controlled in Health."
            )
        } catch {
            if shouldTrackPrompt {
                Analytics.trackPermissionOutcome(kind: "healthkit", outcome: .failed)
            }
            return ConnectedDeviceStatus(provider: Self.providerName, state: .error, lastSuccessfulSync: nil, permissions: [], message: error.localizedDescription)
        }
#else
        return unavailableStatus(message: "HealthKit is unavailable in this build.")
#endif
    }

#if canImport(HealthKit)
    var shareTypes: Set<HKSampleType> {
        var types: Set<HKSampleType> = [workoutType, HKSeriesType.workoutRoute()]
        if let energy = optionalQuantity(.activeEnergyBurned) { types.insert(energy) }
        if let distance = optionalQuantity(.distanceWalkingRunning) { types.insert(distance) }
        return types
    }

    var readTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = [workoutType]
        types.insert(HKSeriesType.workoutRoute())
        insertIfAvailable(optionalQuantity(.heartRate), into: &types)
        insertIfAvailable(optionalQuantity(.restingHeartRate), into: &types)
        insertIfAvailable(optionalQuantity(.heartRateVariabilitySDNN), into: &types)
        insertIfAvailable(optionalQuantity(.stepCount), into: &types)
        insertIfAvailable(optionalQuantity(.distanceWalkingRunning), into: &types)
        insertIfAvailable(optionalQuantity(.activeEnergyBurned), into: &types)
        insertIfAvailable(optionalCategory(.sleepAnalysis), into: &types)
        return types
    }

    enum WorkoutExport: String {
        case allowed = "Workout export on"
        case denied = "Workout write access off"
        case pending = "Set up workout export"
        case disconnected = "Export disconnected"
        case unavailable = "Health unavailable"

        static func status(_ permission: HKAuthorizationStatus, intent: Bool?) -> Self {
            if intent == false { return .disconnected }
            switch permission {
            case .sharingAuthorized: return intent == true ? .allowed : .pending
            case .sharingDenied: return .denied
            case .notDetermined: return .pending
            @unknown default: return .unavailable
            }
        }

        static var ownerIntent: Bool? {
            HealthKitConnectionIntent.load() ?? (HealthKitConnectionIntent.connected() ? true : nil)
        }

        static var current: Self {
            guard HKHealthStore.isHealthDataAvailable() else { return .unavailable }
            return status(HKHealthStore().authorizationStatus(for: HKObjectType.workoutType()),
                          intent: ownerIntent)
        }
    }

    static func permissionOutcome(for status: HKAuthorizationStatus) -> PermissionPromptOutcome {
        switch status {
        case .sharingAuthorized: .granted
        case .sharingDenied: .denied
        case .notDetermined: .dismissed
        @unknown default: .failed
        }
    }
#endif

    func importHealthData(
        localStore: RunSmartLocalStore,
        lookbackDays: Int = 180,
        limit: Int = 100,
        completionOwnerID: UUID? = nil,
        trigger: HealthKitImportTrigger = .manual,
        isCurrentAccount: @escaping () -> Bool = { true }
    ) async -> HealthKitImportResult {
#if canImport(HealthKit)
        guard HKHealthStore.isHealthDataAvailable() else {
            let status = unavailableStatus(message: "Health data is not available on this device.")
            return HealthKitImportResult(status: status, runs: [], wellness: nil, skippedDuplicates: 0)
        }

        let isBackground = trigger == .background
        if !isBackground {
            // Background wakes never show a permission sheet.
            let status = await requestAccess()
            guard status.state == .connected else {
                return HealthKitImportResult(status: status, runs: [], wellness: nil, skippedDuplicates: 0)
            }
        }

        let store = HKHealthStore()
        let existing = localStore.loadRuns()
        let localRunIDs = Set(existing.map(\.id))
        // Daily activity is independent of workouts. Refresh it first, so a failed workout
        // read does not leave Today showing yesterday's steps and sleep.
        let wellness = await readDailySnapshot(store: store)
        // The local store is shared by every account on the device. Each write below
        // rechecks the account, because sign-out or a switch can happen at any await.
        guard isCurrentAccount() else { return Self.accountChangedResult() }
        if let wellness {
            localStore.saveHealthKitDailySnapshot(wellness)
        }

        let accountKey = HealthKitAnchoredImport.accountKey(for: completionOwnerID)
        if let stored = localStore.workoutAnchorData(accountKey: accountKey), Self.unarchiveAnchor(stored) == nil {
            // An unreadable anchor would replay all history as "new"; start over cleanly.
            localStore.setWorkoutAnchorData(nil, accountKey: accountKey)
        }
        if isBackground, localStore.workoutAnchorData(accountKey: accountKey) == nil {
            let waiting = ConnectedDeviceStatus(provider: Self.providerName, state: .connected, lastSuccessfulSync: nil,
                                                permissions: [], message: "Open the app once to finish the first Health import.")
            return HealthKitImportResult(status: waiting, runs: [], wellness: wellness, skippedDuplicates: 0)
        }

        var readRuns: [RecordedRun] = []
        var batch = HealthKitImportBatch()
        let plan: HealthKitAnchoredImport.ReadPlan = isBackground ? .background : .manual(localRunCount: existing.count)
        let outcome = await HealthKitAnchoredImport.run(
            accountKey: accountKey,
            anchors: localStore,
            plan: plan,
            isCurrentAccount: isCurrentAccount,
            fetch: { await anchoredRunningWorkouts(store: store, anchorData: $0) },
            additionalWorkouts: { incremental in
                // Refresh late routes and heart rates, or recover missing history.
                let known = Set(incremental.map(\.uuid))
                let recent = await readRecentRunningWorkoutSamples(
                    store: store,
                    lookbackDays: plan.needsHistoricalRefresh ? lookbackDays : 7,
                    limit: plan.needsHistoricalRefresh ? limit : 20
                )
                return recent?.filter { !known.contains($0.uuid) }
            },
            stage: { workouts, isFirstImport in
                var selected = isFirstImport
                    ? HealthKitAnchoredImport.firstImportSelection(workouts, startDate: \.startDate, now: Date(),
                                                                    lookbackDays: lookbackDays, limit: limit)
                    : workouts
                if !isFirstImport && !isBackground {
                    let known = Set(selected.map(\.uuid))
                    let lookupIDs = HealthKitImportBatch.lookupRetryIDs(existing, ownerID: completionOwnerID,
                                                                       isHidden: localStore.isRunHidden)
                        .filter { !known.contains($0) }
                    if !lookupIDs.isEmpty {
                        selected += await readWorkouts(store: store, uuids: lookupIDs) ?? []
                    }
                }
                let read = await recordedRuns(from: selected, store: store, localRunIDs: localRunIDs)
                // Reading heart rate and routes awaits; the account may have changed meanwhile.
                guard isCurrentAccount() else { return 0 }
                readRuns = read
                batch = HealthKitImportBatch.apply(readRuns, existing: existing, completionOwnerID: completionOwnerID,
                                                   isHidden: localStore.isRunHidden, save: { localStore.stageHealthImport($0) })
                return batch.imported.count + batch.refreshed.count
            },
            hideDeleted: { ids in
                ids.reduce(0) { count, id in count + (localStore.hideDeletedHealthWorkout(providerActivityID: id) ? 1 : 0) }
            }
        )

        guard !outcome.accountChanged else { return Self.accountChangedResult() }

        guard !outcome.readFailed else {
            // Includes the locked-device case (Health data is encrypted while locked): try later.
            let failed = ConnectedDeviceStatus(provider: Self.providerName, state: .error, lastSuccessfulSync: nil,
                                               permissions: [], message: "Apple Health could not be read. Please try syncing again.")
            return HealthKitImportResult(status: failed, runs: [], wellness: wellness, skippedDuplicates: 0)
        }

        batch.addStoredPendingWork(existing, ownerID: completionOwnerID, isHidden: localStore.isRunHidden)

        for run in batch.imported {
            Analytics.trackHealthKitWorkoutImported(sourceApp: run.healthSourceApp ?? .other, trigger: trigger)
        }

        let imported = batch.imported
        let refreshed = batch.refreshed
        let message = readRuns.isEmpty && wellness == nil && outcome.wasFirstImport
            ? "No readable Health workouts or daily data found. Check running data and read permissions in Health, then sync again."
            : "Imported \(imported.count) Health workouts. Refreshed \(refreshed.count) existing workouts."
        let importStatus = ConnectedDeviceStatus(
            provider: Self.providerName,
            state: .connected,
            lastSuccessfulSync: readRuns.isEmpty && wellness == nil && outcome.wasFirstImport ? nil : Date(),
            permissions: [],
            message: message
        )
        return HealthKitImportResult(status: importStatus, runs: imported, wellness: wellness, skippedDuplicates: batch.skipped,
                                     refreshedRuns: refreshed, completionRetries: batch.retries, uploadRetries: batch.uploadRetries,
                                     hiddenDeletedCount: outcome.hiddenCount)
#else
        let status = unavailableStatus(message: "HealthKit is unavailable in this build.")
        return HealthKitImportResult(status: status, runs: [], wellness: nil, skippedDuplicates: 0)
#endif
    }

    /// `allowPermissionPrompt` is true only for the save right after the runner finishes a run, where the
    /// prompt has context. A background save (a recovered run saved while a new run starts) writes with
    /// the permissions it already has and never shows the Health sheet.
    func save(_ run: RecordedRun, allowPermissionPrompt: Bool, isOwnerCurrent: () -> Bool) async {
#if canImport(HealthKit)
        // Only RunSmart's own recordings go back to Health; imported runs came from there.
        guard isOwnerCurrent(), run.source == .runSmart, HKHealthStore.isHealthDataAvailable() else { return }
        let store = HKHealthStore()
        // Only an opted-in runner finishing a run can get a new permission sheet.
        let intent = WorkoutExport.ownerIntent
        let export = WorkoutExport.status(store.authorizationStatus(for: workoutType), intent: intent)
        guard export == .allowed || (export == .pending && intent == true && allowPermissionPrompt) else { return }

        // One save per run at a time: the second caller waits, then finds the first one's workout.
        await HealthKitSaveGate.shared.acquire(run.id)
        defer { Task { await HealthKitSaveGate.shared.release(run.id) } }

        // Runners who allowed the old set (workouts only) are asked for route, distance and
        // energy here, right after a run, never at launch. Anything they decline is left out.
        let canExport = await HealthKitSavePolicy.canExport(isOwnerCurrent: isOwnerCurrent) {
            guard allowPermissionPrompt else { return false }
            return (try? await authorizationRequestStatus(for: store)) == .shouldRequest
        } requestPermission: {
            _ = try? await store.requestAuthorization(toShare: shareTypes, read: readTypes)
        } isAlreadySaved: {
            guard WorkoutExport.current == .allowed else { return nil }
            return await isAlreadySaved(run, store: store)
        }
        guard canExport, isOwnerCurrent(), WorkoutExport.current == .allowed else { return }
        await writeWorkout(for: run, store: store, isOwnerCurrent: isOwnerCurrent)
#endif
    }

    /// Body mass is requested separately, in context from the calorie settings.
    /// A nil result covers unavailable/denied/no-data without inferring read consent.
    func readBodyMassKg(requestPermission: Bool) async -> Double? {
#if canImport(HealthKit)
        guard HKHealthStore.isHealthDataAvailable(),
              let type = HKObjectType.quantityType(forIdentifier: .bodyMass) else { return nil }
        let store = HKHealthStore()
        if requestPermission {
            do {
                try await store.requestAuthorization(toShare: [], read: [type])
            } catch {
                return nil
            }
        }
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
        let predicate = HKQuery.predicateForSamples(withStart: nil, end: Date(), options: .strictEndDate)
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: 1, sortDescriptors: [sort]) { _, samples, _ in
                let value = (samples?.first as? HKQuantitySample)?.quantity.doubleValue(for: .gramUnit(with: .kilo))
                continuation.resume(returning: value.flatMap { $0.isFinite && $0 > 0 ? $0 : nil })
            }
            store.execute(query)
        }
#else
        return nil
#endif
    }

    private func unavailableStatus(message: String) -> ConnectedDeviceStatus {
        ConnectedDeviceStatus(provider: Self.providerName, state: .error, lastSuccessfulSync: nil, permissions: [], message: message)
    }
}

#if canImport(HealthKit)
private extension HealthKitSyncService {
    var workoutType: HKWorkoutType { HKObjectType.workoutType() }

    func canWrite(_ type: HKObjectType, store: HKHealthStore) -> Bool {
        store.authorizationStatus(for: type) == .sharingAuthorized
    }

    /// True when Health already holds a workout written for this RunSmart run, false when it does not,
    /// nil when the query failed (so nothing is known).
    func isAlreadySaved(_ run: RecordedRun, store: HKHealthStore) async -> Bool? {
        let predicate = HKQuery.predicateForObjects(
            withMetadataKey: HealthKitWorkoutPlan.runIDMetadataKey,
            allowedValues: [run.id.uuidString]
        )
        guard let found = await queriedSamples(store: store, sampleType: workoutType, predicate: predicate, limit: 1, sortDescriptors: nil) else {
            return nil
        }
        return !found.isEmpty
    }

    /// Writes the workout, then its route. Each step stands alone: a failed route, energy
    /// or distance write never loses the workout.
    func writeWorkout(for run: RecordedRun, store: HKHealthStore, isOwnerCurrent: () -> Bool) async {
        let plan = HealthKitWorkoutPlan.make(for: run)
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .running
        configuration.locationType = .outdoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())

        do {
            try await HealthKitWorkoutPreparation.run(
                beginCollection: { try await builder.beginCollection(at: plan.start) },
                addMetadata: { try await builder.addMetadata(HealthKitWorkoutPlan.metadata(for: run)) },
                discard: { builder.discardWorkout() }
            )
        } catch {
            return
        }

        if !plan.pauseEvents.isEmpty {
            let events = plan.pauseEvents.map { event in
                HKWorkoutEvent(
                    type: event.kind == .pause ? .pause : .resume,
                    dateInterval: DateInterval(start: event.date, duration: 0),
                    metadata: nil
                )
            }
            try? await builder.addWorkoutEvents(events)
        }

        var samples: [HKSample] = []
        if let type = optionalQuantity(.distanceWalkingRunning), canWrite(type, store: store) {
            samples += plan.distanceSamples.map { sample in
                HKQuantitySample(
                    type: type,
                    quantity: HKQuantity(unit: .meter(), doubleValue: sample.meters),
                    start: sample.start,
                    end: sample.end
                )
            }
        }
        if let energy = plan.energy,
           let type = optionalQuantity(.activeEnergyBurned),
           canWrite(type, store: store) {
            samples.append(HKQuantitySample(
                type: type,
                quantity: HKQuantity(unit: .kilocalorie(), doubleValue: energy.kilocalories),
                start: energy.start,
                end: energy.end,
                metadata: [HealthKitWorkoutPlan.energyEstimateMetadataKey: true]
            ))
        }
        if !samples.isEmpty {
            try? await builder.addSamples(samples)
        }

        do {
            try await builder.endCollection(at: plan.end)
        } catch {
            return
        }
        guard isOwnerCurrent() else {
            builder.discardWorkout()
            return
        }
        guard let workout = try? await builder.finishWorkout(), isOwnerCurrent() else { return }

        await writeRoute(plan.routeSegments, for: workout, runID: run.id, store: store, isOwnerCurrent: isOwnerCurrent)
    }

    func writeRoute(_ segments: [[RunRoutePoint]], for workout: HKWorkout, runID: UUID, store: HKHealthStore, isOwnerCurrent: () -> Bool) async {
        guard !segments.isEmpty, canWrite(HKSeriesType.workoutRoute(), store: store) else { return }
        let routeBuilder = HKWorkoutRouteBuilder(healthStore: store, device: .local())
        do {
            for segment in segments {
                try await routeBuilder.insertRouteData(segment.map(HealthKitWorkoutPlan.location(for:)))
            }
            guard isOwnerCurrent() else {
                routeBuilder.discard()
                return
            }
            _ = try await routeBuilder.finishRoute(
                with: workout,
                metadata: [HealthKitWorkoutPlan.runIDMetadataKey: runID.uuidString]
            )
        } catch {
            routeBuilder.discard()
        }
    }

    var permissionLabels: [String] {
        ["Workouts", "Routes", "Heart Rate", "Resting HR", "HRV", "Steps", "Sleep", "Active Energy"]
    }

    func authorizationRequestStatus(for store: HKHealthStore) async throws -> HKAuthorizationRequestStatus {
        try await withCheckedThrowingContinuation { continuation in
            store.getRequestStatusForAuthorization(toShare: shareTypes, read: readTypes) { status, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: status)
                }
            }
        }
    }

    func optionalQuantity(_ identifier: HKQuantityTypeIdentifier) -> HKQuantityType? {
        HKObjectType.quantityType(forIdentifier: identifier)
    }

    func optionalCategory(_ identifier: HKCategoryTypeIdentifier) -> HKCategoryType? {
        HKObjectType.categoryType(forIdentifier: identifier)
    }

    func insertIfAvailable(_ objectType: HKObjectType?, into types: inout Set<HKObjectType>) {
        guard let objectType else { return }
        types.insert(objectType)
    }

    /// The import stopped because the signed-in account changed. Nothing was written
    /// for the new account; the caller drops this result.
    static func accountChangedResult() -> HealthKitImportResult {
        let status = ConnectedDeviceStatus(provider: providerName, state: .connected, lastSuccessfulSync: nil,
                                           permissions: [], message: "Health sync stopped because the account changed.")
        return HealthKitImportResult(status: status, runs: [], wellness: nil, skippedDuplicates: 0)
    }

    static func unarchiveAnchor(_ data: Data) -> HKQueryAnchor? {
        try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: data)
    }

    /// Running workouts added and workouts deleted since `anchorData` (all history when nil).
    /// Nil when Health reports an error, including while the device is locked.
    func anchoredRunningWorkouts(store: HKHealthStore, anchorData: Data?) async -> HealthKitAnchoredChanges<HKWorkout>? {
        let anchor = anchorData.flatMap(Self.unarchiveAnchor)
        return await withCheckedContinuation { continuation in
            let query = HKAnchoredObjectQuery(
                type: workoutType,
                predicate: HKQuery.predicateForWorkouts(with: .running),
                anchor: anchor,
                limit: HKObjectQueryNoLimit
            ) { _, samples, deletedObjects, newAnchor, error in
                guard error == nil else {
                    continuation.resume(returning: nil)
                    return
                }
                let anchorData = newAnchor.flatMap {
                    try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true)
                }
                continuation.resume(returning: HealthKitAnchoredChanges(
                    workouts: samples as? [HKWorkout] ?? [],
                    deletedWorkoutIDs: (deletedObjects ?? []).map { $0.uuid.uuidString },
                    newAnchorData: anchorData
                ))
            }
            store.execute(query)
        }
    }

    func readRecentRunningWorkoutSamples(store: HKHealthStore, lookbackDays: Int, limit: Int) async -> [HKWorkout]? {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -lookbackDays, to: Date()) ?? Date()
        let datePredicate = HKQuery.predicateForSamples(withStart: start, end: Date(), options: [])
        let runPredicate = HKQuery.predicateForWorkouts(with: .running)
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [datePredicate, runPredicate])
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)

        guard let samples = await queriedSamples(
            store: store,
            sampleType: workoutType,
            predicate: predicate,
            limit: limit,
            sortDescriptors: [sort]
        ) else { return nil }
        return samples as? [HKWorkout] ?? []
    }

    func readWorkouts(store: HKHealthStore, uuids: [UUID]) async -> [HKWorkout]? {
        let predicate = HKQuery.predicateForObjects(with: Set(uuids))
        guard let samples = await queriedSamples(store: store, sampleType: workoutType, predicate: predicate,
                                                 limit: uuids.count, sortDescriptors: nil) else { return nil }
        return samples as? [HKWorkout] ?? []
    }

    func recordedRuns(from workouts: [HKWorkout], store: HKHealthStore, localRunIDs: Set<UUID>) async -> [RecordedRun] {
        var runs: [RecordedRun] = []
        for workout in workouts {
            // RunSmart wrote this one itself and still has the run. After a reinstall the run is
            // not stored locally, so the Health copy is imported (it is where the GPS comes back from).
            if HealthKitWorkoutPlan.isStoredLocally(metadata: workout.metadata, localRunIDs: localRunIDs) { continue }
            let heartRate = await averageHeartRateBPM(for: workout, store: store)
            let routePoints = await routePoints(for: workout, store: store)
            var planID: UUID?
            var planLookupFailed = false
            do { planID = try await workout.workoutPlan?.id }
            catch { planLookupFailed = true }
            let snapshot = HealthKitWorkoutSnapshot(
                uuid: workout.uuid,
                startedAt: workout.startDate,
                endedAt: workout.endDate,
                duration: workout.duration,
                distanceMeters: workout.totalDistance?.doubleValue(for: .meter()),
                averageHeartRateBPM: heartRate,
                routePoints: routePoints,
                plannedWorkoutID: planID,
                planLookupFailed: planLookupFailed,
                sourceBundleID: workout.sourceRevision.source.bundleIdentifier
            )
            runs.append(HealthKitRecordedRunMapper.recordedRun(from: snapshot))
        }
        return runs
    }

    func averageHeartRateBPM(for workout: HKWorkout, store: HKHealthStore) async -> Int? {
        guard let type = optionalQuantity(.heartRate) else { return nil }
        let predicate = HKQuery.predicateForObjects(from: workout)
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .discreteAverage) { _, stats, _ in
                let unit = HKUnit.count().unitDivided(by: .minute())
                guard let value = stats?.averageQuantity()?.doubleValue(for: unit), value.isFinite else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: Int(value.rounded()))
            }
            store.execute(query)
        }
    }

    func routePoints(for workout: HKWorkout, store: HKHealthStore) async -> [RunRoutePoint] {
        let predicate = HKQuery.predicateForObjects(from: workout)
        let routes = await samples(store: store, sampleType: HKSeriesType.workoutRoute(), predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]) as? [HKWorkoutRoute] ?? []
        var points: [RunRoutePoint] = []
        for route in routes {
            points.append(contentsOf: await locations(for: route, store: store).enumerated().map { index, location in
                RunRoutePoint(
                    latitude: location.coordinate.latitude,
                    longitude: location.coordinate.longitude,
                    timestamp: location.timestamp,
                    horizontalAccuracy: location.horizontalAccuracy,
                    altitude: location.altitude,
                    startsNewSegment: index == 0
                )
            })
        }
        return points.sorted { $0.timestamp < $1.timestamp }
    }

    func locations(for route: HKWorkoutRoute, store: HKHealthStore) async -> [CLLocation] {
        await withCheckedContinuation { continuation in
            var locations: [CLLocation] = []
            let query = HKWorkoutRouteQuery(route: route) { _, batch, done, _ in
                if let batch {
                    locations.append(contentsOf: batch)
                }
                if done {
                    continuation.resume(returning: locations)
                }
            }
            store.execute(query)
        }
    }

    func readDailySnapshot(store: HKHealthStore) async -> HealthKitDailySnapshot? {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())
        let end = Date()

        async let steps = quantitySum(.stepCount, unit: .count(), start: start, end: end, store: store)
        async let activeEnergy = quantitySum(.activeEnergyBurned, unit: .kilocalorie(), start: start, end: end, store: store)
        async let restingHR = quantityAverage(.restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()), start: start, end: end, store: store)
        async let hrv = quantityAverage(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), start: start, end: end, store: store)
        async let sleep = sleepDuration(start: calendar.date(byAdding: .day, value: -1, to: start) ?? start, end: end, store: store)

        let hrvValue = await hrv

        let snapshot = await HealthKitDailySnapshot(
            date: end,
            steps: steps.map { Int($0.rounded()) },
            restingHeartRateBPM: restingHR.map { Int($0.rounded()) },
            hrvMilliseconds: hrvValue,
            // Any HRV read from HealthKit is attributed to Apple Health (see policy note above).
            hrvSource: hrvValue != nil ? .appleHealth : .unknown,
            sleepSeconds: sleep,
            activeEnergyKilocalories: activeEnergy
        )

        if snapshot.steps == nil,
           snapshot.restingHeartRateBPM == nil,
           snapshot.hrvMilliseconds == nil,
           snapshot.sleepSeconds == nil,
           snapshot.activeEnergyKilocalories == nil {
            return nil
        }
        return snapshot
    }

    func quantitySum(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, start: Date, end: Date, store: HKHealthStore) async -> Double? {
        guard let type = optionalQuantity(identifier) else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum) { _, stats, _ in
                continuation.resume(returning: stats?.sumQuantity()?.doubleValue(for: unit))
            }
            store.execute(query)
        }
    }

    func quantityAverage(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, start: Date, end: Date, store: HKHealthStore) async -> Double? {
        guard let type = optionalQuantity(identifier) else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .discreteAverage) { _, stats, _ in
                continuation.resume(returning: stats?.averageQuantity()?.doubleValue(for: unit))
            }
            store.execute(query)
        }
    }

    func sleepDuration(start: Date, end: Date, store: HKHealthStore) async -> TimeInterval? {
        guard let type = optionalCategory(.sleepAnalysis) else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let samples = await samples(store: store, sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: nil) as? [HKCategorySample] ?? []
        let asleepValues = Set([
            HKCategoryValueSleepAnalysis.asleepCore.rawValue,
            HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
            HKCategoryValueSleepAnalysis.asleepREM.rawValue,
            HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue
        ])
        let total = samples
            .filter { asleepValues.contains($0.value) }
            .reduce(0.0) { $0 + $1.endDate.timeIntervalSince($1.startDate) }
        return total > 0 ? total : nil
    }

    func samples(
        store: HKHealthStore,
        sampleType: HKSampleType,
        predicate: NSPredicate?,
        limit: Int,
        sortDescriptors: [NSSortDescriptor]?
    ) async -> [HKSample] {
        await queriedSamples(store: store, sampleType: sampleType, predicate: predicate, limit: limit, sortDescriptors: sortDescriptors) ?? []
    }

    /// Like `samples`, but nil when the query reports an error, so a failed read is not mistaken for "no samples".
    func queriedSamples(
        store: HKHealthStore,
        sampleType: HKSampleType,
        predicate: NSPredicate?,
        limit: Int,
        sortDescriptors: [NSSortDescriptor]?
    ) async -> [HKSample]? {
        await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: sampleType, predicate: predicate, limit: limit, sortDescriptors: sortDescriptors) { _, samples, error in
                if error != nil {
                    continuation.resume(returning: nil)
                } else {
                    continuation.resume(returning: samples ?? [])
                }
            }
            store.execute(query)
        }
    }
}
#endif
