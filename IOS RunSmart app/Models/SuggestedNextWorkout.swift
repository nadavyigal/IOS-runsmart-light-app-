import Foundation

/// The suggested next run in a report, and how it relates to the plan the runner already has.
extension StructuredNextWorkout {
    /// Reports saved before 1.3.3 carry this note. It was only written for the plan's own next run.
    private var isOldPlanCopy: Bool { notes?.contains("deterministic") == true }

    var isAlreadyInPlan: Bool { plannedWorkoutID != nil || isOldPlanCopy }

    /// The note for the reader, without words about how the app made it.
    var displayNotes: String? { isOldPlanCopy ? nil : notes }

    /// Nil when the plan gave no target, so the card shows no empty row.
    var displayTarget: String? {
        guard let target = target?.trimmingCharacters(in: .whitespacesAndNewlines), !target.isEmpty else { return nil }
        return target
    }

    /// Drops "already in your plan" when that workout is no longer in the plan. Nil: no plan to check against.
    func checked(against planWorkoutIDs: Set<UUID>?) -> StructuredNextWorkout {
        guard let id = plannedWorkoutID, let planWorkoutIDs, !planWorkoutIDs.contains(id) else { return self }
        var copy = self
        copy.plannedWorkoutID = nil
        return copy
    }

    /// Marks a suggestion that repeats a run the plan has that day. Without a readable date it claims nothing.
    func matched(to upcoming: [WorkoutSummary], calendar: Calendar = .current) -> StructuredNextWorkout {
        guard plannedWorkoutID == nil, let date = TrainingPlanRepository.readableDate(of: self) else { return self }
        let type = TrainingPlanRepository.suggestedWorkoutType(title: title)
        let distance = TrainingPlanRepository.distanceKm(from: distance) ?? TrainingPlanRepository.distanceKm(from: title)
        let same = upcoming.first { workout in
            !workout.isComplete && PlanPresentationModels.isWorkout(workout)
                && calendar.isDate(workout.scheduledDate, inSameDayAs: date)
                && TrainingPlanRepository.isSameRun(
                    type: type, distance: distance,
                    plannedType: workout.kind.supabaseType,
                    plannedDistance: PlanPresentationModels.plannedDistanceKm(from: workout.distance)
                )
        }
        guard let same else { return self }
        var copy = self
        copy.plannedWorkoutID = same.id
        copy.scheduledDate = CoachReadDay.iso(same.scheduledDate, calendar: calendar)
        return copy
    }
}

extension TrainingPlanRepository {
    /// The date itself when the suggestion has one, else what its label says, else tomorrow.
    static func suggestedWorkoutDate(for suggestion: StructuredNextWorkout) -> Date {
        readableDate(of: suggestion) ?? suggestedWorkoutDate(nil)
    }

    static func readableDate(of suggestion: StructuredNextWorkout) -> Date? {
        suggestion.scheduledDate.flatMap(ISO8601DateFormatter.shortDate.date(from:)) ?? parsedWorkoutDate(suggestion.dateLabel)
    }

    /// The same distance on the same day is the same run. The type decides only when a distance is unknown.
    static func isSameRun(type: String, distance: Double?, plannedType: String, plannedDistance: Double?) -> Bool {
        guard let distance, let plannedDistance, distance > 0, plannedDistance > 0 else { return type == plannedType }
        return abs(distance - plannedDistance) < 0.25
    }

    static func planAlreadyHas(date: String, type: String, distance: Double, in workouts: [DBWorkout]) -> Bool {
        workouts.contains {
            !$0.completed && $0.scheduledDate == date
                && isSameRun(type: type, distance: distance, plannedType: $0.type, plannedDistance: $0.distance)
        }
    }
}
