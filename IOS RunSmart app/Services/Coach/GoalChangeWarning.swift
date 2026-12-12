import Combine
import Foundation
import Network
import Supabase

// C7.9 (D2): a linked athlete whose plan has coach-set future workouts sees how many the
// goal change replaces before anything is saved (spec §C.5 P5 Phase 1). On "Change
// anyway" the replacement goes through M6b's `athlete_replace_training_plan` with that
// count, and the RPC logs the coach's "Changed goal" event. A coach-published plan gets
// C8.5's block instead (P5 Phase 2), handled before this runs.

/// Exact copy from spec §C.5 P5 Phase 1 and C7.9 AC 6. Names are bidi-isolated.
enum GoalChangeCopy {
    static let title = "Change your goal?"
    static let changeAnyway = "Change anyway"
    static let cancel = "Cancel"
    /// [ASSUMPTION copy, C7.9 AC 6]
    static let needsConnection = "Changing your plan needs a connection."

    static func body(coach: String, count: Int) -> String {
        BidiText.fill(
            "{Coach} set your plan. Changing your goal replaces {k} workouts {Coach} set, and {Coach} will see the change.",
            ["Coach": coach]
        ).replacingOccurrences(of: "{k}", with: String(count))
    }

    static func groupBody(coach: String) -> String {
        BidiText.fill(
            "{Coach} set your group's plan. Changing your goal gives you your own plan and {Coach} will see the change.",
            ["Coach": coach]
        )
    }
}

/// One counted warning waiting for the athlete's answer.
struct GoalChangeWarningRequest: Identifiable, Equatable, Sendable {
    let id = UUID()
    let count: Int
    let isGroupPlan: Bool
}

/// What happens before a goal save, decided from facts the service gathered.
enum GoalChangePreflight: Equatable, Sendable {
    /// Save, then replace with this acknowledged count (nil: not linked, the solo path).
    case proceed(acknowledgedCount: Int?)
    /// The athlete chose Cancel. Nothing was saved.
    case cancelled
    /// Linked and offline. "Changing your plan needs a connection." Nothing was saved.
    case offline
}

/// The result of one write of a generated plan.
enum PlanPersistOutcome: Equatable, Sendable {
    case saved
    case failed(PlanGenerationFailureReason)
    /// `count_changed`: the coach edited meanwhile. The server's current count.
    case countChanged(Int)
}

/// The goal saved on the profile before a change. It tells a runs-per-week-only change
/// apart (AC 4), and it is what gets written back when the athlete cancels the
/// `count_changed` re-warn after the new goal was already saved (AC 3).
struct GoalSnapshot: Equatable, Sendable {
    var name: String
    var goal: String
    var experience: String
    var age: Int?
    var averageWeeklyDistanceKm: Double?
    var trainingDataSource: String?
    var trainingDataUpdatedAt: String?
    var preferredTimes: [String]
    var daysPerWeek: Int
    var coachingStyle: String
}

enum GoalChangeFlow {
    /// AC 4 (PRD FR-2e): the goal stays the same and only runs per week changes.
    /// Without a saved goal to compare with, it counts as a goal change.
    static func isRunsPerWeekOnly(previous: GoalSnapshot?, goal: String, weeklyRunDays: Int) -> Bool {
        guard let previous else { return false }
        let normalize = { (value: String) in value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        return normalize(previous.goal) == normalize(goal) && previous.daysPerWeek != weeklyRunDays
    }

    /// AC 1, AC 4, AC 6. A solo athlete keeps today's path untouched. A linked athlete
    /// needs a connection. On an Individual plan, k = 0 saves through the RPC with no
    /// warning. A Group Plan athlete is warned with the group wording even at k = 0,
    /// because a goal change gives them their own plan; a runs-per-week-only change
    /// keeps them on the group plan with no warning, unless coach workouts would go.
    static func preflight(
        linked: Bool,
        isOnline: () async -> Bool,
        lockedCount: () async -> Int,
        confirm: (Int) async -> Bool,
        notifyOffline: () async -> Void,
        isGroupPlan: () async -> Bool = { false },
        runsPerWeekOnly: Bool = false
    ) async -> GoalChangePreflight {
        guard linked else { return .proceed(acknowledgedCount: nil) }
        guard await isOnline() else {
            await notifyOffline()
            return .offline
        }
        let count = await lockedCount()
        var warns = count > 0
        if !warns, !runsPerWeekOnly {
            warns = await isGroupPlan()
        }
        guard warns else { return .proceed(acknowledgedCount: count) }
        return await confirm(count) ? .proceed(acknowledgedCount: count) : .cancelled
    }

    /// AC 2, AC 3. Writes the plan with the acknowledged count. On `count_changed` the
    /// warning shows again with the server's number; "Change anyway" retries with it.
    /// Gives up after `maxAttempts` writes so a coach editing nonstop can't loop it.
    /// `onDeclined` runs when the athlete cancels that re-warn, so the caller can put
    /// the old goal back: the new goal was saved before the plan write started.
    static func persist(
        acknowledgedCount: Int?,
        maxAttempts: Int = 3,
        write: (Int?) async -> PlanPersistOutcome,
        confirm: (Int) async -> Bool,
        onDeclined: () async -> Void = {}
    ) async -> PlanGenerationFailureReason? {
        var count = acknowledgedCount
        for _ in 0..<max(1, maxAttempts) {
            switch await write(count) {
            case .saved:
                return nil
            case .failed(let reason):
                return reason
            case .countChanged(let current):
                guard await confirm(current) else {
                    await onDeclined()
                    return .cancelled
                }
                count = current
            }
        }
        return .coachWorkoutsPresent
    }

    /// The current count from a `count_changed` error (M6b puts it in `detail`).
    static func currentCount(from error: Error) -> Int? {
        guard CoachLockError.classify(error) == .countChanged else { return nil }
        if let postgrest = error as? PostgrestError, let detail = postgrest.detail {
            return Int(detail.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }
}

/// Holds the one warning on screen and resumes the service when the athlete answers.
/// `CoachLockNoticeModifier` presents `pending`.
@MainActor
final class GoalChangeWarningCenter: ObservableObject {
    static let shared = GoalChangeWarningCenter()

    @Published private(set) var pending: GoalChangeWarningRequest?
    @Published private(set) var showsOfflineNotice = false

    private var continuation: CheckedContinuation<Bool, Never>?
    private var lastHandled: Date?
    private let timeout: TimeInterval

    init(timeout: TimeInterval = 300) {
        self.timeout = timeout
    }

    /// True right after the warning was cancelled or the offline line showed, so a
    /// caller that only gets `false` back (the goal wizard) shows no error of its own.
    func handledRecently(within seconds: TimeInterval = 10, now: Date = Date()) -> Bool {
        guard let lastHandled else { return false }
        return now.timeIntervalSince(lastHandled) < seconds
    }

    /// Shows the warning and waits. False on Cancel, on timeout, or when a newer
    /// warning replaces this one.
    func confirm(count: Int, isGroupPlan: Bool) async -> Bool {
        resolve(false)
        let request = GoalChangeWarningRequest(count: count, isGroupPlan: isGroupPlan)
        let accepted = await withCheckedContinuation { continuation in
            self.continuation = continuation
            self.pending = request
            let timeout = self.timeout
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                guard let self, self.pending?.id == request.id else { return }
                self.resolve(false)
            }
        }
        if !accepted { lastHandled = Date() }
        return accepted
    }

    func resolve(_ accepted: Bool) {
        pending = nil
        let waiting = continuation
        continuation = nil
        waiting?.resume(returning: accepted)
    }

    func notifyOffline() {
        lastHandled = Date()
        showsOfflineNotice = true
    }

    func dismissOfflineNotice() {
        showsOfflineNotice = false
    }
}

extension Notification.Name {
    /// C7.9 AC 3: the old goal was written back after a cancelled re-warn. The session
    /// reloads the profile so the screens show the goal that is saved.
    static let runSmartGoalChangeReverted = Notification.Name("RunSmartGoalChangeReverted")
}

/// One-shot reachability read for the AC 6 check.
enum GoalChangeConnectivity {
    static func isOnline() async -> Bool {
        await withCheckedContinuation { continuation in
            let monitor = NWPathMonitor()
            let once = OnceFlag()
            monitor.pathUpdateHandler = { path in
                guard once.take() else { return }
                monitor.cancel()
                continuation.resume(returning: path.status == .satisfied)
            }
            monitor.start(queue: DispatchQueue(label: "runsmart.goalchange.path"))
        }
    }

    private final class OnceFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var taken = false

        func take() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if taken { return false }
            taken = true
            return true
        }
    }
}
