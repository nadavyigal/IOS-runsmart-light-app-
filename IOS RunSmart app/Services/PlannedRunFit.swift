import Foundation

/// F05: how much of a planned workout a run covered, for the runner's own screens.
enum PlannedRunFit {
    /// Nil when the run covered the plan by the coach's 80% rule, or when the plan has no target.
    static func shortfall(run: RecordedRun, workout: WorkoutSummary) -> String? {
        let plannedKm = PlanPresentationModels.plannedDistanceKm(from: workout.distance)
        let ranKm = run.distanceMeters / 1_000
        let result = WorkoutAdherence.measure(
            plannedKm: plannedKm, plannedMinutes: workout.durationMinutes,
            ranKm: ranKm, ranSeconds: Int(run.movingTimeSeconds)
        )
        guard result == .partial else { return nil }
        if plannedKm > 0 {
            let planned = plannedKm.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "en_US_POSIX")))
            return "You ran \(String(format: "%.2f", ranKm)) of \(planned) km planned."
        }
        return "You ran \(Int(run.movingTimeSeconds / 60)) of \(workout.durationMinutes ?? 0) min planned."
    }
}

extension PostActivityOutcome {
    /// Nil when the plan was covered, or when the run was not a planned one.
    var planShortfall: String? {
        completedWorkout.flatMap { PlannedRunFit.shortfall(run: canonicalRun, workout: $0) }
    }
}
