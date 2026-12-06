import Foundation

/// One plotted day: recent load, plus the runner's usual range for that day.
///
/// The range is expressed against that day's base, which is why it moves with
/// training history rather than sitting at a fixed height. It describes what
/// is usual for this runner; it is not a safe/unsafe zone.
struct TrainingLoadChartPoint: Hashable, Identifiable {
    let date: Date
    let acuteLoad: Double
    let usualLow: Double
    let usualHigh: Double
    /// Load ratio for that day. Non-optional because only scored days are plotted.
    let acwr: Double

    var id: Date { date }

    var isInsideUsualRange: Bool {
        acuteLoad >= usualLow && acuteLoad <= usualHigh
    }
}

/// Which series the Training Load screen is showing.
enum TrainingLoadMode: String, CaseIterable, Hashable {
    case acuteLoad
    case loadRatio
}

/// One run's load in the last 7 days, with the method that produced it.
struct ExerciseLoadEntry: Hashable, Identifiable {
    let id: UUID
    let date: Date
    /// Nil when the run had no input for any method.
    let load: Double?
    let durationMinutes: Int
    let distanceKm: Double
    let method: TrainingAnalytics.LoadMethod

    /// Runs of the last `days`, newest first.
    static func acuteWindow(
        runs: [RecordedRun],
        thresholds: TrainingThresholds,
        days: Int = 7,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [ExerciseLoadEntry] {
        guard days > 0 else { return [] }
        let start = calendar.date(byAdding: .day, value: -days, to: now) ?? now

        return runs
            .filter { $0.startedAt >= start && $0.startedAt <= now }
            .sorted { $0.startedAt > $1.startedAt }
            .map { run in
                let result = TrainingLoadCalculator.loadResult(for: run, thresholds: thresholds)
                return ExerciseLoadEntry(
                    id: run.id,
                    date: run.startedAt,
                    load: result.load,
                    durationMinutes: Int((run.movingTimeSeconds / 60.0).rounded()),
                    distanceKm: run.distanceMeters / 1000.0,
                    method: result.method
                )
            }
    }
}

/// View state for the Training Load chart. Pure and testable: numbers and a
/// status, never user-facing copy.
struct TrainingLoadPresentation: Hashable {

    /// The runner's usual range for recent load, as a share of base. Must stay in
    /// lockstep with `TrainingLoadCalculator.status(for:)` (0.8 / 1.3).
    static let usualRatioRange: ClosedRange<Double> = 0.8...1.3

    let points: [TrainingLoadChartPoint]
    let currentAcuteLoad: Double?
    let currentChronicLoad: Double?
    let currentACWR: Double?
    let status: TrainingLoadStatus
    /// Days in the window that actually have enough history to be scored.
    let daysCollected: Int
    let windowDays: Int

    var hasChart: Bool { !points.isEmpty }

    static let empty = TrainingLoadPresentation(
        points: [],
        currentAcuteLoad: nil,
        currentChronicLoad: nil,
        currentACWR: nil,
        status: .insufficientData,
        daysCollected: 0,
        windowDays: 0
    )

    /// Days that cannot be scored yet are dropped rather than plotted as zero.
    static func make(from series: [DailyTrainingLoadPoint]) -> TrainingLoadPresentation {
        let scored = series.filter { $0.status != .insufficientData }

        let points = scored.compactMap { day -> TrainingLoadChartPoint? in
            guard let acwr = day.acwr else { return nil }
            return TrainingLoadChartPoint(
                date: day.date,
                acuteLoad: day.acuteLoad,
                usualLow: day.chronicLoad * usualRatioRange.lowerBound,
                usualHigh: day.chronicLoad * usualRatioRange.upperBound,
                acwr: acwr
            )
        }

        let latest = series.last
        return TrainingLoadPresentation(
            points: points,
            currentAcuteLoad: latest.map(\.acuteLoad),
            currentChronicLoad: latest.map(\.chronicLoad),
            currentACWR: latest?.acwr,
            status: latest?.status ?? .insufficientData,
            daysCollected: points.count,
            windowDays: series.count
        )
    }
}
