import Foundation

/// Training metrics for the post-run debrief, only those that exist for this run
/// (spec: web `specs/runsmart-training-analytics.md`, section 8). The coach is told
/// to mention a metric only when it is present here; nil fields are never sent.
nonisolated struct RunDebriefMetrics: Hashable, Encodable, Sendable {
    /// 100 = one hour at threshold effort.
    var runLoad: Double?
    /// "pace", "heart_rate" or "rpe".
    var loadMethod: String?
    /// Share of threshold effort, for example 0.72.
    var effortRatio: Double?
    /// Present only when the route has altitude, so the hill adjustment means something.
    var hillAdjustedPaceMinPerKm: Double?
    var recentLoad: Double?
    var base: Double?
    /// "lower than usual", "about usual", "higher than usual", "much higher than usual".
    var loadTrend: String?
    /// For example "fastest 1 km in 90 days".
    var bestEffort: String?

    var isEmpty: Bool {
        runLoad == nil && effortRatio == nil && hillAdjustedPaceMinPerKm == nil
            && recentLoad == nil && base == nil && loadTrend == nil && bestEffort == nil
    }

    /// Pure: callers pass the run, the stored history (may include the run) and thresholds.
    @MainActor static func make(
        run: RecordedRun,
        history: [RecordedRun],
        thresholds: TrainingThresholds,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> RunDebriefMetrics? {
        var metrics = RunDebriefMetrics()
        let points = run.routePoints.isEmpty ? [] : TrainingAnalytics.Point.from(run.routePoints)

        let result = TrainingLoadCalculator.loadResult(for: run, thresholds: thresholds)
        if let load = result.load {
            metrics.runLoad = (load * 10).rounded() / 10
            metrics.loadMethod = result.method.rawValue
        }
        switch result.method {
        case .pace:
            if let speed = TrainingAnalytics.hillAdjustedSpeed(points), let threshold = thresholds.thresholdSpeed, threshold > 0 {
                metrics.effortRatio = rounded2(min(speed / threshold, TrainingAnalytics.Constants.ratioCap))
            }
        case .heartRate:
            if let hr = run.averageHeartRateBPM, let threshold = thresholds.thresholdHR, threshold > 0 {
                metrics.effortRatio = rounded2(min(Double(hr) / threshold, TrainingAnalytics.Constants.ratioCap))
            }
        case .rpe, .none:
            break
        }

        if points.contains(where: { $0.alt != nil }), let speed = TrainingAnalytics.hillAdjustedSpeed(points), speed > 0 {
            metrics.hillAdjustedPaceMinPerKm = rounded2(1_000 / speed / 60)
        }

        var all = history.filter { $0.id != run.id }
        all.append(run)
        let snapshot = TrainingLoadCalculator.snapshot(runs: all, thresholds: thresholds, now: now, calendar: calendar)
        if snapshot.status != .insufficientData {
            metrics.recentLoad = snapshot.acuteLoad.rounded()
            metrics.base = snapshot.chronicLoad.rounded()
            metrics.loadTrend = trendWords(snapshot.status)
        }

        metrics.bestEffort = bestEffortNote(run: run, points: points, history: history, now: now, calendar: calendar)
        return metrics.isEmpty ? nil : metrics
    }

    private static func rounded2(_ value: Double) -> Double { (value * 100).rounded() / 100 }

    private static func trendWords(_ status: TrainingLoadStatus) -> String? {
        switch status {
        case .lowerThanUsual: return "lower than usual"
        case .aboutUsual: return "about usual"
        case .higherThanUsual: return "higher than usual"
        case .muchHigherThanUsual: return "much higher than usual"
        case .insufficientData: return nil
        }
    }

    /// "fastest 1 km in 90 days" when this run beat every other run's best 1 km in the
    /// last 90 days (at least three earlier runs with GPS, so a first run is not a "record").
    @MainActor private static func bestEffortNote(run: RecordedRun, points: [TrainingAnalytics.Point], history: [RecordedRun], now: Date, calendar: Calendar) -> String? {
        guard !points.isEmpty,
              let mine = TrainingAnalytics.bestDistanceSeconds(TrainingAnalytics.perSecondSeries(points).raw, meters: 1_000) else { return nil }
        let start = calendar.date(byAdding: .day, value: -90, to: now) ?? now
        let others = history
            .filter { $0.id != run.id && $0.startedAt >= start && $0.startedAt < run.startedAt && !$0.routePoints.isEmpty }
            .compactMap { TrainingAnalytics.bestDistanceSeconds(TrainingAnalytics.perSecondSeries(TrainingAnalytics.Point.from($0.routePoints)).raw, meters: 1_000) }
        guard others.count >= 3, mine < (others.min() ?? Int.max) else { return nil }
        return "fastest 1 km in 90 days"
    }
}

/// Whether training metrics may go to the cloud debrief (server + AI vendor).
/// Off until Nadav decides health-data consent (workout-sync spec decision 6.2;
/// hard rule 8: no new health data leaves the device without that decision).
/// The on-device debrief always gets them.
enum DebriefMetricsSharing {
    static let isCloudEnabled = false
}
