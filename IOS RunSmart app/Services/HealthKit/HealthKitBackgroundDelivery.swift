import Foundation
#if canImport(HealthKit)
import HealthKit
#endif

/// Calls HealthKit's observer completion handler exactly once.
///
/// iOS stops waking the app for background delivery when the handler is not
/// called, so it runs on every path: immediately on an observer error, after
/// the sync finishes, or when the time budget (about 30 s in the background)
/// is nearly used up, whichever comes first. Local staging and the anchor are
/// saved inside the sync before uploads, so a timeout loses no data; uploads
/// stay pending and retry on the next wake or launch.
nonisolated enum HealthKitObserverWake {
    static let defaultBudget: Duration = .seconds(25)

    static func handle(
        observerError: Error?,
        budget: Duration = defaultBudget,
        sync: @escaping @Sendable () async -> Void,
        completion: @escaping @Sendable () -> Void
    ) async {
        let once = OnceFlag()
        guard observerError == nil else {
            if once.claim() { completion() }
            return
        }
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                await sync()
                if once.claim() { completion() }
            }
            group.addTask {
                try? await Task.sleep(for: budget)
                if once.claim() { completion() }
            }
            // Whichever path finishes first has called the handler. sync() does not check
            // cancellation, so it runs on until iOS suspends the app; pending uploads retry later.
            await group.next()
            group.cancelAll()
        }
    }

    final class OnceFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var claimed = false

        func claim() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard !claimed else { return false }
            claimed = true
            return true
        }
    }
}

#if canImport(HealthKit)
/// Wakes the app when Apple Health saves a new workout, so runs arrive without
/// opening the app. Registered on every launch (including background launches)
/// while Health is connected, as HealthKit requires.
///
/// Needs the `com.apple.developer.healthkit.background-delivery` entitlement and
/// the matching capability on the App ID. Background delivery cannot be
/// exercised in the Simulator; see docs/qa/healthkit-background-delivery-device-checklist.md.
nonisolated final class HealthKitBackgroundDelivery: @unchecked Sendable {
    static let shared = HealthKitBackgroundDelivery()

    private let store = HKHealthStore()
    private let lock = NSLock()
    private var observer: HKObserverQuery?
    private var sync: (@Sendable () async -> Void)?
    private var isSyncing = false
    private var hasSeenInitialCallback = false

    /// Starts observing and enables background delivery. Safe to call repeatedly.
    func start(sync: @escaping @Sendable () async -> Void) {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        lock.lock()
        self.sync = sync
        let alreadyRunning = observer != nil
        lock.unlock()
        guard !alreadyRunning else { return }

        let workoutType = HKObjectType.workoutType()
        let query = HKObserverQuery(sampleType: workoutType, predicate: nil) { [weak self] _, completionHandler, error in
            let completion: @Sendable () -> Void = { completionHandler() }
            guard let self else {
                completion()
                return
            }
            Task.detached { await self.handleWake(error: error, completion: completion) }
        }
        lock.lock()
        observer = query
        lock.unlock()
        store.execute(query)

        store.enableBackgroundDelivery(for: workoutType, frequency: .immediate) { success, error in
            if !success {
                print("[HealthKitBackgroundDelivery] enableBackgroundDelivery failed:", error?.localizedDescription ?? "unknown")
            }
        }
    }

    /// Stops observing and turns background delivery off (Health disconnected or signed out).
    func stop() {
        lock.lock()
        let query = observer
        observer = nil
        sync = nil
        hasSeenInitialCallback = false
        lock.unlock()
        if let query { store.stop(query) }
        store.disableBackgroundDelivery(for: HKObjectType.workoutType()) { _, _ in }
    }

    private func handleWake(error: Error?, completion: @escaping @Sendable () -> Void) async {
        let initial = markCallbackSeen()
        await MainActor.run { Analytics.trackHealthKitBackgroundWake(initial: initial) }
        guard let sync = claimSync() else {
            completion()
            return
        }
        await HealthKitObserverWake.handle(
            observerError: error,
            sync: { [weak self] in
                await sync()
                self?.finishSync()
            },
            completion: completion
        )
        if error != nil { finishSync() }
    }

    /// The sync to run, or nil when none is registered or one is already running
    /// (a wake during a running import has nothing new to add).
    private func claimSync() -> (@Sendable () async -> Void)? {
        lock.lock()
        defer { lock.unlock() }
        guard !isSyncing, let sync else { return nil }
        isSyncing = true
        return sync
    }

    /// True for the first callback after `start`, which HealthKit sends immediately.
    private func markCallbackSeen() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let initial = !hasSeenInitialCallback
        hasSeenInitialCallback = true
        return initial
    }

    private func finishSync() {
        lock.lock()
        isSyncing = false
        lock.unlock()
    }
}
#endif
