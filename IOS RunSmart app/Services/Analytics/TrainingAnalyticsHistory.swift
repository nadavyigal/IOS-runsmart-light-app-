import Foundation

/// The history behind run load, trends, thresholds and the consistency tiles.
///
/// Screens list runs with `recentRuns()` (14 days). The analytics need 120 days
/// for the base load and 90 days for the threshold estimate; fed the short list,
/// a steady runner's older weeks read as rest and today looks like a spike.
/// Today, Plan, Profile and Training Load all load through here.
struct TrainingAnalyticsHistory {
    var runs: [RecordedRun]
    var thresholds: TrainingThresholds

    static func load(
        from services: RunLogging,
        thresholdStore: TrainingThresholdStore = .shared,
        now: Date = Date(),
        calendar: Calendar = .current
    ) async -> TrainingAnalyticsHistory {
        let runs = await services.analyticsRuns()
        return TrainingAnalyticsHistory(
            runs: runs,
            thresholds: thresholdStore.resolved(runs: runs, now: now, calendar: calendar)
        )
    }

    func loadMetrics(now: Date = Date(), calendar: Calendar = .current) -> TrainingLoadMetrics {
        TrainingLoadCalculator.snapshot(runs: runs, thresholds: thresholds, now: now, calendar: calendar)
    }

    func optimizationSummary(goal: String, now: Date = Date(), calendar: Calendar = .current) -> ProfileOptimizationSummary {
        ProfileOptimizationSummary.make(goal: goal, runs: runs, thresholds: thresholds, now: now, calendar: calendar)
    }
}
