import Foundation

/// How recent load compares with the runner's base. Descriptive only: this is
/// not an injury-risk scale (spec: web `specs/runsmart-training-analytics.md`).
///
/// Raw values are kept from the old names because the Flex Week request sends
/// them to the coach_message prompt (`load_status`); the UI never shows them.
enum TrainingLoadStatus: String, Hashable {
    case insufficientData
    case lowerThanUsual = "detraining"
    case aboutUsual = "optimal"
    case higherThanUsual = "elevated"
    case muchHigherThanUsual = "highRisk"
}

struct TrainingLoadMetrics: Hashable {
    /// Recent load: 7-day exponentially weighted run load.
    let acuteLoad: Double
    /// Base: 42-day exponentially weighted run load.
    let chronicLoad: Double
    /// Load ratio = recent load / base; nil when base is zero or data is insufficient.
    let acwr: Double?
    let status: TrainingLoadStatus
    /// Yesterday's base minus yesterday's recent load. Positive = fresher than usual.
    var freshness: Double = 0
    /// Change in base over the last 7 days, in load points.
    var weeklyRamp: Double? = nil
}

/// One day of the training-load timeline, evaluated at the end of that day.
struct DailyTrainingLoadPoint: Hashable, Identifiable {
    let date: Date
    let acuteLoad: Double
    let chronicLoad: Double
    let acwr: Double?
    let status: TrainingLoadStatus
    var dailyLoad: Double = 0

    var id: Date { date }
}

/// Run load and its trends (spec D6-D8, approved 2026-11-30):
/// - one scale: 100 load points = one hour at threshold effort;
/// - per run, the first method with real inputs: pace (hill-adjusted, needs a
///   threshold pace and a GPS route), heart rate (average HR vs threshold HR),
///   the runner's own effort rating, else no load. Never an assumed effort;
/// - base (42-day) and recent load (7-day) are exponentially weighted daily load.
/// The math lives in `TrainingAnalytics` and matches the web app through shared vectors.
/// Pure and deterministic: callers inject runs, thresholds, now and calendar.
enum TrainingLoadCalculator {

    /// Runs with a load needed in the last 28 days before a day is scored. Shared with
    /// the UI so the "n of 4 runs" copy cannot drift from the rule.
    static let minimumRunsForScoring = 4
    /// History used for base; about three base time constants.
    static let historyDays = 120

    static func loadResult(for run: RecordedRun, thresholds: TrainingThresholds) -> TrainingAnalytics.LoadResult {
        let hillAdjusted: Double? = (thresholds.thresholdSpeed != nil && !run.routePoints.isEmpty)
            ? TrainingAnalytics.hillAdjustedSpeed(TrainingAnalytics.Point.from(run.routePoints))
            : nil
        return TrainingAnalytics.runLoad(TrainingAnalytics.LoadInput(
            movingSeconds: run.movingTimeSeconds,
            hillAdjustedSpeed: hillAdjusted,
            thresholdSpeed: thresholds.thresholdSpeed,
            averageHR: run.averageHeartRateBPM.map(Double.init),
            thresholdHR: thresholds.thresholdHR,
            rpe: run.rpe
        ))
    }

    /// Nil when the run has no input for any method.
    static func sessionLoad(for run: RecordedRun, thresholds: TrainingThresholds) -> Double? {
        loadResult(for: run, thresholds: thresholds).load
    }

    /// Runs with a load inside the trailing window, i.e. the ones counting toward `minimumRunsForScoring`.
    static func runsInWindow(
        runs: [RecordedRun],
        thresholds: TrainingThresholds,
        days: Int = 28,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Int {
        guard days > 0 else { return 0 }
        let start = calendar.date(byAdding: .day, value: -days, to: now) ?? now
        return runs.filter {
            $0.startedAt >= start && $0.startedAt <= now && sessionLoad(for: $0, thresholds: thresholds) != nil
        }.count
    }

    /// Daily series for the timeline, oldest first, one point per day over the trailing `days`.
    /// The final day is clamped to `now`, so runs later today are not counted.
    static func series(
        runs: [RecordedRun],
        thresholds: TrainingThresholds,
        days: Int = 28,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [DailyTrainingLoadPoint] {
        guard days > 0 else { return [] }
        let today = calendar.startOfDay(for: now)
        let totalDays = max(days, historyDays)
        guard let firstDay = calendar.date(byAdding: .day, value: -(totalDays - 1), to: today) else { return [] }

        // Each run's load once, bucketed by start day.
        var loadByDay: [Int: Double] = [:]
        var loadedRunDays: [Int] = []
        for run in runs where run.startedAt <= now && run.startedAt >= firstDay {
            guard let load = sessionLoad(for: run, thresholds: thresholds) else { continue }
            let index = calendar.dateComponents([.day], from: firstDay, to: calendar.startOfDay(for: run.startedAt)).day ?? -1
            guard index >= 0 && index < totalDays else { continue }
            loadByDay[index, default: 0] += load
            loadedRunDays.append(index)
        }
        let dailyLoads = (0..<totalDays).map { loadByDay[$0] ?? 0 }
        let trends = TrainingAnalytics.loadTrends(dailyLoads)

        return ((totalDays - days)..<totalDays).compactMap { index -> DailyTrainingLoadPoint? in
            guard let date = calendar.date(byAdding: .day, value: index, to: firstDay) else { return nil }
            let point = trends[index]
            let runsInChronicWindow = loadedRunDays.filter { $0 > index - 28 && $0 <= index }.count
            let scored = runsInChronicWindow >= minimumRunsForScoring && point.base > 0
            return DailyTrainingLoadPoint(
                date: date,
                acuteLoad: point.recent,
                chronicLoad: point.base,
                acwr: scored ? point.ratio : nil,
                status: scored ? status(for: point.ratio ?? 0) : .insufficientData,
                dailyLoad: dailyLoads[index]
            )
        }
    }

    static func snapshot(
        runs: [RecordedRun],
        thresholds: TrainingThresholds,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> TrainingLoadMetrics {
        let points = series(runs: runs, thresholds: thresholds, days: historyDays, now: now, calendar: calendar)
        guard let latest = points.last else {
            return TrainingLoadMetrics(acuteLoad: 0, chronicLoad: 0, acwr: nil, status: .insufficientData)
        }
        let weekAgo = points.count > 7 ? points[points.count - 8] : nil
        let yesterday = points.count > 1 ? points[points.count - 2] : nil
        return TrainingLoadMetrics(
            acuteLoad: latest.acuteLoad,
            chronicLoad: latest.chronicLoad,
            acwr: latest.acwr,
            status: latest.status,
            freshness: yesterday.map { $0.chronicLoad - $0.acuteLoad } ?? 0,
            weeklyRamp: weekAgo.map { latest.chronicLoad - $0.chronicLoad }
        )
    }

    /// Ratio bands; the upper bounds are half-open (exactly 1.3 is "higher than usual").
    static func status(for ratio: Double) -> TrainingLoadStatus {
        switch ratio {
        case ..<0.8: return .lowerThanUsual
        case ..<1.3: return .aboutUsual
        case ..<1.5: return .higherThanUsual
        default: return .muchHigherThanUsual
        }
    }
}
