import Foundation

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
final class TrainingThresholdStore {
    static let shared = TrainingThresholdStore()

    static let paceKey = "runsmart.thresholds.paceSecondsPerKm"
    static let heartRateKey = "runsmart.thresholds.heartRate"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var enteredPaceSecondsPerKm: Double? {
        get { (defaults.object(forKey: Self.paceKey) as? NSNumber)?.doubleValue }
        set {
            if let newValue, newValue > 0 { defaults.set(newValue, forKey: Self.paceKey) } else { defaults.removeObject(forKey: Self.paceKey) }
        }
    }

    var enteredHeartRate: Int? {
        get { (defaults.object(forKey: Self.heartRateKey) as? NSNumber)?.intValue }
        set {
            if let newValue, newValue > 0 { defaults.set(newValue, forKey: Self.heartRateKey) } else { defaults.removeObject(forKey: Self.heartRateKey) }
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

    func clear() {
        defaults.removeObject(forKey: Self.paceKey)
        defaults.removeObject(forKey: Self.heartRateKey)
    }
}
