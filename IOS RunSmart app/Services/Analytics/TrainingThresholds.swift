import Foundation
import Supabase

/// Where a threshold value came from. Estimated values are shown as "estimated".
enum ThresholdSource: String, Hashable {
    case entered
    case estimated
}

/// Threshold pace (as speed, m/s) and threshold heart rate used by run load.
/// Entered values win; otherwise both are estimated from the runner's own best
/// ~45-minute efforts in the last 90 days. Nil means "not known yet": runs
/// then fall back to the next load method, never to a default.
struct TrainingThresholds: Hashable {
    var thresholdSpeed: Double?
    var thresholdHR: Double?
    var speedSource: ThresholdSource?
    var hrSource: ThresholdSource?

    static let none = TrainingThresholds(thresholdSpeed: nil, thresholdHR: nil, speedSource: nil, hrSource: nil)

    /// Threshold pace in seconds per km, for display.
    var paceSecondsPerKm: Double? {
        thresholdSpeed.flatMap { $0 > 0 ? 1_000 / $0 : nil }
    }

    static let estimateWindowDays = 90

    static func resolve(
        enteredPaceSecondsPerKm: Double?,
        enteredHR: Int?,
        runs: [RecordedRun],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> TrainingThresholds {
        let start = calendar.date(byAdding: .day, value: -estimateWindowDays, to: now) ?? now
        let recent = runs.filter { $0.startedAt >= start && $0.startedAt <= now }
        let estimate = TrainingAnalytics.estimateThresholds(recent.map { run in
            TrainingAnalytics.ThresholdRun(
                movingSeconds: run.movingTimeSeconds,
                distanceMeters: run.distanceMeters,
                averageHR: run.averageHeartRateBPM.map(Double.init),
                route: run.routePoints.isEmpty ? nil : TrainingAnalytics.Point.from(run.routePoints)
            )
        })

        var thresholds = TrainingThresholds.none
        if let pace = enteredPaceSecondsPerKm, pace > 0 {
            thresholds.thresholdSpeed = 1_000 / pace
            thresholds.speedSource = .entered
        } else if let speed = estimate.thresholdSpeed {
            thresholds.thresholdSpeed = speed
            thresholds.speedSource = .estimated
        }
        if let hr = enteredHR, hr > 0 {
            thresholds.thresholdHR = Double(hr)
            thresholds.hrSource = .entered
        } else if let hr = estimate.thresholdHR {
            thresholds.thresholdHR = hr
            thresholds.hrSource = .estimated
        }
        return thresholds
    }
}

/// The runner's own threshold entries. Stored on this device only; never uploaded.
/// Entries are kept per account, so a second runner who signs in on the same
/// device never sees (or gets load computed from) the first runner's values.
final class TrainingThresholdStore {
    static let shared = TrainingThresholdStore()

    static let keyPrefix = "runsmart.thresholds."
    static let signedOutScope = "signed-out"

    private let defaults: UserDefaults
    private let accountID: () -> String?

    init(
        defaults: UserDefaults = .standard,
        accountID: @escaping () -> String? = TrainingThresholdStore.currentAccountID
    ) {
        self.defaults = defaults
        self.accountID = accountID
    }

    static func currentAccountID() -> String? {
#if DEBUG
        if RunSmartDemoMode.isEnabled { return RunSmartDemoMode.userID.uuidString }
#endif
        return SupabaseManager.client.auth.currentUser?.id.uuidString
    }

    static func paceKey(scope: String) -> String { "\(keyPrefix)\(scope).paceSecondsPerKm" }
    static func heartRateKey(scope: String) -> String { "\(keyPrefix)\(scope).heartRate" }

    private var scope: String { accountID()?.lowercased() ?? Self.signedOutScope }

    var enteredPaceSecondsPerKm: Double? {
        get { (defaults.object(forKey: Self.paceKey(scope: scope)) as? NSNumber)?.doubleValue }
        set {
            let key = Self.paceKey(scope: scope)
            if let newValue, newValue > 0 { defaults.set(newValue, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
    }

    var enteredHeartRate: Int? {
        get { (defaults.object(forKey: Self.heartRateKey(scope: scope)) as? NSNumber)?.intValue }
        set {
            let key = Self.heartRateKey(scope: scope)
            if let newValue, newValue > 0 { defaults.set(newValue, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
    }

    func resolved(runs: [RecordedRun], now: Date = Date(), calendar: Calendar = .current) -> TrainingThresholds {
        TrainingThresholds.resolve(
            enteredPaceSecondsPerKm: enteredPaceSecondsPerKm,
            enteredHR: enteredHeartRate,
            runs: runs,
            now: now,
            calendar: calendar
        )
    }

    /// Clears the signed-in account's entries.
    func clear() {
        defaults.removeObject(forKey: Self.paceKey(scope: scope))
        defaults.removeObject(forKey: Self.heartRateKey(scope: scope))
    }

    /// Account deletion: clears one account's entries. Other accounts on this device keep theirs.
    func clear(accountID: String) {
        let scope = accountID.lowercased()
        defaults.removeObject(forKey: Self.paceKey(scope: scope))
        defaults.removeObject(forKey: Self.heartRateKey(scope: scope))
    }

    /// Removes every threshold entry on this device. The
    /// session may already be gone when this runs, so it does not rely on scope.
    func clearAllAccounts() {
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(Self.keyPrefix) {
            defaults.removeObject(forKey: key)
        }
    }
}
