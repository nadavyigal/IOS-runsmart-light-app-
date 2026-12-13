import Foundation

/// Where the per-account HealthKit workout anchor lives. Data is an archived
/// `HKQueryAnchor`; nil means "no anchor yet" (first import).
protocol HealthKitAnchorStoring {
    func workoutAnchorData(accountKey: String) -> Data?
    func setWorkoutAnchorData(_ data: Data?, accountKey: String)
}

/// One anchored read: new workouts since the anchor, ids of deleted workouts,
/// and the anchor to store once they are handled.
struct HealthKitAnchoredChanges<Workout> {
    var workouts: [Workout]
    var deletedWorkoutIDs: [String]
    var newAnchorData: Data?
}

/// The ordering rules of an anchored import, kept free of HealthKit so they
/// can be tested:
/// - the anchor is saved only after new runs are staged locally and deleted
///   runs are hidden, so a crash or a killed background task re-delivers the
///   same changes instead of losing them;
/// - a failed read keeps the old anchor;
/// - the anchor belongs to one account; another account starts from nil;
/// - if the signed-in account changes while the read is pending, nothing is
///   staged, hidden or saved: the local store is shared by every account.
enum HealthKitAnchoredImport {
    static let guestAccountKey = "guest"

    static func accountKey(for userID: UUID?) -> String {
        userID?.uuidString.lowercased() ?? guestAccountKey
    }

    enum ReadPlan {
        case background
        case manual(localRunCount: Int)

        var restartFromHistory: Bool {
            if case .manual(0) = self { return true }
            return false
        }

        // Build 58 can leave one newly saved run beside an older anchor. Keep
        // processing incremental deletions, but also look back beyond the last week.
        var needsHistoricalRefresh: Bool {
            if case .manual(1) = self { return true }
            return false
        }
    }

    struct Outcome: Equatable {
        var stagedCount: Int
        var hiddenCount: Int
        var anchorSaved: Bool
        var readFailed: Bool
        var wasFirstImport: Bool
        var accountChanged: Bool = false
    }

    static func run<Workout>(
        accountKey: String,
        anchors: HealthKitAnchorStoring,
        plan: ReadPlan = .background,
        isCurrentAccount: () -> Bool = { true },
        fetch: (Data?) async -> HealthKitAnchoredChanges<Workout>?,
        additionalWorkouts: ([Workout]) async -> [Workout]? = { _ in nil },
        stage: ([Workout], _ isFirstImport: Bool) async -> Int,
        hideDeleted: ([String]) -> Int
    ) async -> Outcome {
        // Override the read only. Don't destroy a valid anchor on failure or account switch.
        let previous = plan.restartFromHistory ? nil : anchors.workoutAnchorData(accountKey: accountKey)
        let isFirstImport = previous == nil
        guard let changes = await fetch(previous) else {
            return Outcome(stagedCount: 0, hiddenCount: 0, anchorSaved: false, readFailed: true, wasFirstImport: isFirstImport)
        }

        let stopped = Outcome(stagedCount: 0, hiddenCount: 0, anchorSaved: false, readFailed: false,
                              wasFirstImport: isFirstImport, accountChanged: true)
        guard isCurrentAccount() else { return stopped }

        var workouts = changes.workouts
        if !isFirstImport, case .manual = plan {
            let extra = await additionalWorkouts(workouts)
            guard isCurrentAccount() else { return stopped }
            // A new incremental run could take the count above one and make a failed
            // recovery impossible to retry. Only the normal weekly refresh is optional.
            if plan.needsHistoricalRefresh && extra == nil {
                return Outcome(stagedCount: 0, hiddenCount: 0, anchorSaved: false,
                               readFailed: true, wasFirstImport: false)
            }
            workouts += extra ?? []
        }
        // `stage` awaits Health reads; it rechecks the account itself before writing.
        let staged = await stage(workouts, isFirstImport)
        // Hiding and the anchor save run with no await between them and this check.
        guard isCurrentAccount() else {
            return Outcome(stagedCount: staged, hiddenCount: 0, anchorSaved: false, readFailed: false,
                           wasFirstImport: isFirstImport, accountChanged: true)
        }
        // Deletions before the first anchor refer to history we never imported.
        let hidden = isFirstImport ? 0 : hideDeleted(changes.deletedWorkoutIDs)

        var saved = false
        if let newAnchor = changes.newAnchorData {
            anchors.setWorkoutAnchorData(newAnchor, accountKey: accountKey)
            saved = true
        }
        return Outcome(stagedCount: staged, hiddenCount: hidden, anchorSaved: saved, readFailed: false, wasFirstImport: isFirstImport)
    }

    /// First import keeps today's behavior: the newest `limit` runs from the last `lookbackDays`.
    static func firstImportSelection<Workout>(
        _ workouts: [Workout],
        startDate: (Workout) -> Date,
        now: Date,
        lookbackDays: Int,
        limit: Int,
        calendar: Calendar = .current
    ) -> [Workout] {
        let cutoff = calendar.date(byAdding: .day, value: -lookbackDays, to: now) ?? now
        return Array(
            workouts
                .filter { startDate($0) >= cutoff }
                .sorted { startDate($0) > startDate($1) }
                .prefix(limit)
        )
    }
}

/// A background wake must not change what the Devices screen says unless it
/// actually synced. A locked phone makes the Health read fail (data is
/// encrypted while locked); saving that as an error would show Health as
/// broken until the next manual sync. A wake before the first import has
/// nothing to report either.
enum HealthKitBackgroundStatusPolicy {
    static func shouldSaveDeviceStatus(trigger: HealthKitImportTrigger, status: ConnectedDeviceStatus) -> Bool {
        switch trigger {
        case .manual:
            return true
        case .background:
            return status.state == .connected && status.lastSuccessfulSync != nil
        }
    }
}
