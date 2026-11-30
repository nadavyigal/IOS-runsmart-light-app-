import Foundation

/// The three "Coach optimizing for" tiles on Profile, from the runner's own data only.
/// Every value is "--" with a reason when its inputs are missing (no example numbers).
struct ProfileOptimizationSummary: Hashable {
    struct Tile: Hashable {
        var title: String
        var value: String
        var detail: String
        /// Nil hides the sparkline.
        var sparkline: [Double]?
    }

    var goal: Tile
    var consistency: Tile
    var base: Tile

    static let loading = ProfileOptimizationSummary(
        goal: Tile(title: "Goal", value: "--", detail: "", sparkline: nil),
        consistency: Tile(title: "Consistency", value: "--", detail: "", sparkline: nil),
        base: Tile(title: "Base", value: "--", detail: "", sparkline: nil)
    )

    static func make(
        goal: String,
        runs: [RecordedRun],
        thresholds: TrainingThresholds,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> ProfileOptimizationSummary {
        // Best 5 km in the last 90 days, from GPS routes.
        let ninetyDaysAgo = calendar.date(byAdding: .day, value: -90, to: now) ?? now
        let best5k = runs
            .filter { $0.startedAt >= ninetyDaysAgo && $0.startedAt <= now && !$0.routePoints.isEmpty }
            .compactMap { run -> Int? in
                let raw = TrainingAnalytics.perSecondSeries(TrainingAnalytics.Point.from(run.routePoints)).raw
                return TrainingAnalytics.bestDistanceSeconds(raw, meters: 5_000)
            }
            .min()
        let goalTile = Tile(
            title: goal.isEmpty ? "Goal" : goal,
            value: best5k.map(formatDuration) ?? "--",
            detail: best5k == nil ? "Needs a 5 km run with GPS" : "Best 5 km, 90 days",
            sparkline: nil
        )

        // Weeks with at least one run, last 4 weeks; sparkline = runs per week, last 8 weeks.
        let weekly = (0..<8).reversed().map { weeksAgo -> Double in
            let end = calendar.date(byAdding: .day, value: -7 * weeksAgo, to: now) ?? now
            let start = calendar.date(byAdding: .day, value: -7, to: end) ?? end
            return Double(runs.filter { $0.startedAt > start && $0.startedAt <= end }.count)
        }
        let activeWeeks = weekly.suffix(4).filter { $0 > 0 }.count
        let consistencyTile = Tile(
            title: "Consistency",
            value: runs.isEmpty ? "--" : "\(activeWeeks) of 4 weeks",
            detail: runs.isEmpty ? "Log a run to start" : "Weeks with a run",
            sparkline: weekly.contains { $0 > 0 } ? weekly : nil
        )

        // Base (42-day load) and its last four weeks, from TrainingLoadCalculator.
        let series = TrainingLoadCalculator.series(runs: runs, thresholds: thresholds, days: 28, now: now, calendar: calendar)
        let latest = series.last
        let scored = latest.map { $0.status != .insufficientData } ?? false
        let baseTile = Tile(
            title: "Base",
            value: scored ? (latest?.chronicLoad ?? 0).formatted(.number.precision(.fractionLength(0))) : "--",
            detail: scored ? statusWord(latest?.status ?? .insufficientData) : "Needs 4 runs with a load",
            sparkline: scored ? stride(from: 0, to: series.count, by: 4).map { series[$0].chronicLoad } + [latest?.chronicLoad ?? 0] : nil
        )

        return ProfileOptimizationSummary(goal: goalTile, consistency: consistencyTile, base: baseTile)
    }

    static func formatDuration(_ seconds: Int) -> String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    private static func statusWord(_ status: TrainingLoadStatus) -> String {
        switch status {
        case .lowerThanUsual: return "Lower than usual"
        case .aboutUsual: return "About usual"
        case .higherThanUsual: return "Higher than usual"
        case .muchHigherThanUsual: return "Much higher than usual"
        case .insufficientData: return "Building"
        }
    }
}
