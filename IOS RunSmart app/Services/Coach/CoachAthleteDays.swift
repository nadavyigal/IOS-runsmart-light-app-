import Foundation

/// The marker a coach sees on one day of the week strip (C5).
enum CoachDayMarker: Equatable {
    case done, partial, missed, extra, planned, rest
    // Story 4.x adds `skippedByCoach` and `draftChange`; nothing produces them yet.

    var label: String {
        switch self {
        case .done: "Done"
        case .partial: "Partial"
        case .missed: "Missed"
        case .extra: "Extra"
        case .planned: "Planned"
        case .rest: "Rest day"
        }
    }

    var icon: String {
        switch self {
        case .done: "checkmark.circle.fill"
        case .partial: "circle.lefthalf.filled"
        case .missed: "minus.circle"
        case .extra: "plus.circle"
        case .planned: "circle.dotted"
        case .rest: "moon"
        }
    }
}

/// One planned workout on a day, with the run that counts for it.
struct CoachDayWorkout: Identifiable, Equatable {
    let workout: CoachWorkoutSummary
    let state: WorkoutAdherence
    let run: CoachRunSummary?
    /// A legacy run with no `workout_id`, paired by date with a workout marked completed (before Story 0.2).
    let matchedByDate: Bool
    var id: UUID { workout.id }
}

struct CoachDay: Identifiable, Equatable {
    let date: Date
    let iso: String
    let workouts: [CoachDayWorkout]
    let extraRuns: [CoachRunSummary]
    /// P4.4: runs under `CoachAthleteDays.minimumCountedSeconds`. Shown as "Not counted", never paired.
    var notCountedRuns: [CoachRunSummary] = []
    var id: String { iso }

    var marker: CoachDayMarker {
        let states = workouts.map(\.state)
        if states.contains(.missed) { return .missed }
        if states.contains(.partial) { return .partial }
        if states.contains(.planned) { return .planned }
        if states.contains(.done) { return .done }
        return extraRuns.isEmpty ? .rest : .extra
    }
}

struct CoachAthleteWeekDays: Equatable {
    let start: Date
    let days: [CoachDay]
}

enum CoachAthleteDays {
    /// P4.4: a run shorter than this is shown as "Not counted" and never marks a workout done or partial.
    static let minimumCountedSeconds = 60

    /// Builds the current and previous week for one athlete, in the coach's week order.
    /// Rest rows are dropped (they are not workouts). Runs are placed on the coach's local day.
    static func weeks(
        workouts: [CoachWorkoutSummary], runs: [CoachRunSummary], now: Date, week: CoachAthleteWeek
    ) -> (current: CoachAthleteWeekDays, previous: CoachAthleteWeekDays) {
        let weeks = calendarWeeks(workouts: workouts, runs: runs, now: now, week: week, upcomingWeeks: 0)
        return (weeks[1], weeks[0])
    }

    /// Last week, this week, then the requested number of future weeks.
    static func calendarWeeks(
        workouts: [CoachWorkoutSummary], runs: [CoachRunSummary], now: Date, week: CoachAthleteWeek,
        upcomingWeeks: Int = 3, showsStoredCompletion: Bool = false
    ) -> [CoachAthleteWeekDays] {
        let calendar = week.calendar
        let start = calendar.date(byAdding: .day, value: -7, to: week.interval.start)!
        let end = calendar.date(byAdding: .day, value: upcomingWeeks * 7, to: week.interval.end)!
        let builder = DayBuilder(
            workouts: workouts, runs: runs, now: now, calendar: calendar,
            rangeStart: start, rangeEnd: end, missedBoundary: CoachReadDay.iso(now, calendar: calendar),
            showsStoredCompletion: showsStoredCompletion
        )
        return (0..<(upcomingWeeks + 2)).map { index in
            let days = (0..<7).map { offset in
                builder.day(at: calendar.date(byAdding: .day, value: index * 7 + offset, to: start)!)
            }
            return CoachAthleteWeekDays(start: days[0].date, days: days)
        }
    }

    /// C7.1: the last `count` days ending today, oldest first, in `calendar`'s days (the coach's
    /// stand-in for the athlete's local days: the read RPCs carry no athlete time zone).
    /// A workout is "missed" once its day is over, or once today passes the 20:00 cutoff.
    static func recentDays(
        workouts: [CoachWorkoutSummary], runs: [CoachRunSummary], now: Date, calendar: Calendar,
        count: Int = 7, missedCutoffHour: Int = WorkoutAdherence.missedCutoffHour
    ) -> [CoachDay] {
        let todayStart = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -(count - 1), to: todayStart)!
        let end = calendar.date(byAdding: .day, value: 1, to: todayStart)!
        let builder = DayBuilder(
            workouts: workouts, runs: runs, now: now, calendar: calendar,
            rangeStart: start, rangeEnd: end,
            missedBoundary: WorkoutAdherence.missedBoundary(now: now, calendar: calendar, cutoffHour: missedCutoffHour)
        )
        return (0..<count).map { builder.day(at: calendar.date(byAdding: .day, value: $0, to: start)!) }
    }

    /// Pairs runs with workouts once, then answers "what happened on this day".
    private struct DayBuilder {
        let calendar: Calendar
        let counted: [CoachWorkoutSummary]
        let byWorkout: [UUID?: [CoachRunSummary]]
        let unlinked: [CoachRunSummary]
        let notCounted: [CoachRunSummary]
        let pairs: [UUID: CoachRunSummary]
        let showsStoredCompletion: Bool
        let linkedIDs: Set<UUID>
        /// `classify` treats a workout dated before this day as missed. Today normally, tomorrow after the cutoff.
        let missedBoundary: String

        init(
            workouts: [CoachWorkoutSummary], runs: [CoachRunSummary], now: Date, calendar: Calendar,
            rangeStart: Date, rangeEnd: Date, missedBoundary: String, showsStoredCompletion: Bool = false
        ) {
            self.calendar = calendar
            self.missedBoundary = missedBoundary
            self.showsStoredCompletion = showsStoredCompletion
            let counted = workouts.filter(WorkoutAdherence.counts)
            let allInRange = runs.filter { $0.completedAt >= rangeStart && $0.completedAt < rangeEnd && $0.completedAt <= now }
            let runsInRange = allInRange.filter { $0.durationSeconds >= CoachAthleteDays.minimumCountedSeconds }
            notCounted = allInRange.filter { $0.durationSeconds < CoachAthleteDays.minimumCountedSeconds }
                .sorted { $0.completedAt < $1.completedAt }
            // A short run's link still blocks "Matched by date", so another run on that day is not paired instead.
            linkedIDs = Set(runs.filter { $0.completedAt <= now }.compactMap(\.workoutID))
            let workoutIDs = Set(counted.map(\.id))
            byWorkout = Dictionary(grouping: runsInRange.filter { $0.workoutID != nil }, by: \.workoutID)

            let inRangeLinkedIDs = Set(allInRange.compactMap(\.workoutID))
            // Extra runs: no `workout_id`, or linked to a workout this screen does not show (in practice a
            // rest row, which is not a workout). Either way it is a real run with no planned workout here.
            // Only runs with a null `workout_id` can be "Matched by date".
            var unlinked = runsInRange.filter { $0.workoutID == nil || !workoutIDs.contains($0.workoutID!) }
                .sorted { $0.completedAt < $1.completedAt }
            var pairs: [UUID: CoachRunSummary] = [:]
            // "Matched by date": a completed workout no run links to, and an unlinked run on the same day.
            for workout in counted.sorted(by: { $0.scheduledDate < $1.scheduledDate })
            where workout.completed && !inRangeLinkedIDs.contains(workout.id) {
                if let index = unlinked.firstIndex(where: {
                    $0.workoutID == nil && CoachReadDay.iso($0.completedAt, calendar: calendar) == workout.scheduledDate
                }) {
                    pairs[workout.id] = unlinked.remove(at: index)
                }
            }
            self.counted = counted
            self.unlinked = unlinked
            self.pairs = pairs
        }

        func day(at date: Date) -> CoachDay {
            let iso = CoachReadDay.iso(date, calendar: calendar)
            let dayWorkouts = counted.filter { $0.scheduledDate == iso }.map { workout -> CoachDayWorkout in
                if let matched = pairs[workout.id] {
                    return CoachDayWorkout(
                        workout: workout, state: WorkoutAdherence.measure(workout: workout, run: matched),
                        run: matched, matchedByDate: true
                    )
                }
                // A stored completion may predate the available run history. If a linked run
                // was read but did not count, keep the ordinary adherence state.
                if showsStoredCompletion, workout.completed, !linkedIDs.contains(workout.id) {
                    return CoachDayWorkout(workout: workout, state: .done, run: nil, matchedByDate: false)
                }
                let linked = byWorkout[workout.id, default: []]
                let state = WorkoutAdherence.state(workout: workout, linkedRuns: linked, today: missedBoundary)
                let run = linked.first { WorkoutAdherence.classify(workout: workout, run: $0, today: missedBoundary) == state }
                    ?? linked.first
                return CoachDayWorkout(workout: workout, state: state, run: run, matchedByDate: false)
            }
            let extras = unlinked.filter { CoachReadDay.iso($0.completedAt, calendar: calendar) == iso }
            let short = notCounted.filter { CoachReadDay.iso($0.completedAt, calendar: calendar) == iso }
            return CoachDay(date: date, iso: iso, workouts: dayWorkouts, extraRuns: extras, notCountedRuns: short)
        }
    }
}

/// Text for planned vs actual. Every value is wrapped in a directional isolate so it keeps its order in RTL.
enum CoachMetricFormat {
    static func isolate(_ text: String) -> String { "\u{2068}\(text)\u{2069}" }

    static func distance(_ km: Double) -> String { isolate(String(format: "%.1f km", km)) }

    static func duration(seconds: Int) -> String {
        let hours = seconds / 3600, minutes = (seconds % 3600) / 60, secs = seconds % 60
        return isolate(hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs)
                       : String(format: "%d:%02d", minutes, secs))
    }

    /// Pace in whole seconds per km, as `workouts.pace` and `workouts.actual_pace` store it.
    static func pace(secondsPerKm: Int) -> String {
        isolate(String(format: "%d:%02d /km", secondsPerKm / 60, secondsPerKm % 60))
    }

    /// Actual pace is computed from the run's duration and distance, because `runs.pace` has no fixed unit.
    static func paceSeconds(for run: CoachRunSummary) -> Int? {
        guard run.distanceKm > 0, run.durationSeconds > 0 else { return nil }
        return Int((Double(run.durationSeconds) / run.distanceKm).rounded())
    }

    static func heartRate(_ bpm: Int) -> String { isolate("\(bpm) bpm") }

    static func distanceDifference(planned: Double, actual: Double) -> String? {
        let diff = (actual - planned) * 10
        guard planned > 0, diff.rounded() != 0 else { return nil }
        return isolate(String(format: "%@%.1f km", diff < 0 ? "−" : "+", abs(diff.rounded()) / 10))
    }

    static func durationDifference(plannedMinutes: Int, actualSeconds: Int) -> String? {
        let diff = actualSeconds - plannedMinutes * 60
        guard plannedMinutes > 0, abs(diff) >= 60 else { return nil }
        return isolate("\(diff < 0 ? "−" : "+")\(abs(diff) / 60) min")
    }

    static func workoutTitle(_ type: String) -> String {
        switch type.lowercased() {
        case "easy": "Easy run"
        case "tempo": "Tempo run"
        case "race-pace": "Race pace run"
        case "intervals": "Intervals"
        case "hill": "Hill repeats"
        case "long": "Long run"
        case "recovery": "Recovery run"
        case "fartlek": "Fartlek run"
        default: type.capitalized
        }
    }

    /// P4.4: the one-word name a week cell has room for.
    static func shortWorkoutName(_ type: String) -> String {
        switch type.lowercased() {
        case "race-pace": "Race"
        case "hill": "Hills"
        default: type.capitalized
        }
    }

    /// One VoiceOver sentence per day cell, for example
    /// "Tuesday 11 November, tempo run, planned 5 kilometres, completed 4.8 kilometres, partial."
    static func spokenDay(_ day: CoachDay, calendar: Calendar, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        var parts = [formatter.string(from: day.date)]
        if day.workouts.isEmpty && day.extraRuns.isEmpty && day.notCountedRuns.isEmpty { return parts[0] + ", rest day." }
        for item in day.workouts {
            parts.append(workoutTitle(item.workout.type).lowercased())
            // B.9: "Set by you, locked."
            if item.workout.isCoachSet { parts.append("set by you, locked") }
            if item.workout.plannedDistance > 0 {
                parts.append("planned \(spokenKm(item.workout.plannedDistance))")
            } else if let minutes = item.workout.plannedDurationMinutes, minutes > 0 {
                parts.append("planned \(minutes) minutes")
            }
            if let run = item.run { parts.append("completed \(spokenKm(run.distanceKm))") }
            parts.append(CoachDayMarker(item.state).label.lowercased())
        }
        for run in day.extraRuns {
            parts.append("extra run, \(spokenKm(run.distanceKm))")
        }
        if !day.notCountedRuns.isEmpty { parts.append("run under a minute, not counted") }
        return parts.joined(separator: ", ") + "."
    }

    private static func spokenKm(_ km: Double) -> String {
        let value = km.rounded() == km ? String(Int(km)) : String(format: "%.1f", km)
        return "\(value) kilometres"
    }
}

extension CoachDayMarker {
    init(_ state: WorkoutAdherence) {
        switch state {
        case .done: self = .done
        case .partial: self = .partial
        case .missed: self = .missed
        case .planned: self = .planned
        case .extra: self = .extra
        }
    }
}
