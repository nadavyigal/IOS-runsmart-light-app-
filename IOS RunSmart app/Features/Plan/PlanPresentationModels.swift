import Foundation

struct PlanWeekSummary: Identifiable, Hashable {
    var id: String
    var weekNumber: Int
    var startDate: Date
    var endDate: Date
    var workouts: [WorkoutSummary]
    var isCurrentWeek: Bool
    var calendar: Calendar = .current

    var dateRangeLabel: String {
        let formatter = DateFormatter.shortMonthUpper(calendar: calendar)
        let startMonth = formatter.string(from: startDate).uppercased(with: calendar.locale ?? .current)
        let endMonth = formatter.string(from: endDate).uppercased(with: calendar.locale ?? .current)
        let startDay = calendar.component(.day, from: startDate)
        let endDay = calendar.component(.day, from: endDate)
        if startMonth == endMonth {
            return "\(startMonth) \(startDay) - \(endDay)"
        }
        return "\(startMonth) \(startDay) - \(endMonth) \(endDay)"
    }

    var totalWorkouts: Int {
        visibleWorkouts.count
    }

    // WP-44 S3 (review fix): the weekly total naive-parsed every distance label,
    // so "8 x 400m" counted as 8 km and Strength's "45 min" counted as 45 km —
    // the audit's literal "86.20 km vs summed ~36 km" (§10 B10). Interval
    // notation now uses the WP-43 S4 parser and non-distance labels count as 0.
    var totalDistanceKm: Double {
        visibleWorkouts.reduce(0) { $0 + PlanPresentationModels.plannedDistanceKm(from: $1.distance) }
    }

    var totalDistanceLabel: String {
        String(format: "%.2fkm", totalDistanceKm)
    }

    var visibleWorkouts: [WorkoutSummary] {
        workouts.filter { PlanPresentationModels.isWorkout($0) }
    }
}

enum PlanPresentationModels {
    static func monthQueryBounds(for month: Date, calendar: Calendar = .current) -> (start: Date, end: Date) {
        guard let interval = calendar.dateInterval(of: .month, for: month) else {
            return (month, month)
        }
        let monthStartWeek = calendar.dateInterval(of: .weekOfYear, for: interval.start)?.start ?? interval.start
        let lastMonthDay = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end
        let monthEndWeek = calendar.dateInterval(of: .weekOfYear, for: lastMonthDay)?.end ?? interval.end
        let end = calendar.date(byAdding: .second, value: -1, to: monthEndWeek) ?? monthEndWeek
        return (monthStartWeek, end)
    }

    static func makeWeeks(
        displayedMonth: Date,
        workouts: [WorkoutSummary],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [PlanWeekSummary] {
        guard let monthInterval = calendar.dateInterval(of: .month, for: displayedMonth) else { return [] }
        let bounds = monthQueryBounds(for: displayedMonth, calendar: calendar)
        var weekStart = bounds.start
        var summaries: [PlanWeekSummary] = []
        var index = 1

        while weekStart <= bounds.end {
            let weekEndExclusive = calendar.date(byAdding: .day, value: 7, to: weekStart) ?? weekStart
            let weekEnd = calendar.date(byAdding: .second, value: -1, to: weekEndExclusive) ?? weekEndExclusive
            let overlapsMonth = weekEnd >= monthInterval.start && weekStart < monthInterval.end
            let weekWorkouts = workouts
                .filter { $0.scheduledDate >= weekStart && $0.scheduledDate < weekEndExclusive }
                .sorted { $0.scheduledDate < $1.scheduledDate }

            if overlapsMonth, !weekWorkouts.isEmpty {
                summaries.append(
                    PlanWeekSummary(
                        id: ISO8601DateFormatter.shortDate.string(from: weekStart),
                        weekNumber: index,
                        startDate: weekStart,
                        endDate: weekEnd,
                        workouts: weekWorkouts,
                        isCurrentWeek: now >= weekStart && now < weekEndExclusive,
                        calendar: calendar
                    )
                )
            }

            weekStart = weekEndExclusive
            index += 1
        }

        return summaries
    }

    static func uniqueWorkouts(_ collections: [[WorkoutSummary]]) -> [WorkoutSummary] {
        var seen = Set<String>()
        return collections
            .flatMap { $0 }
            .filter { workout in
                let key = [
                    workout.id.uuidString,
                    ISO8601DateFormatter.shortDate.string(from: workout.scheduledDate),
                    workout.title,
                    workout.distance
                ].joined(separator: "|")
                let fallbackKey = [
                    ISO8601DateFormatter.shortDate.string(from: workout.scheduledDate),
                    workout.title,
                    workout.distance
                ].joined(separator: "|")
                guard !seen.contains(key), !seen.contains(fallbackKey) else { return false }
                seen.insert(key)
                seen.insert(fallbackKey)
                return true
            }
    }

    // Plan labels are also inputs to Flex Week, route matching and the live workout guide.
    nonisolated static func normalizedDistance(_ label: String) -> String {
        label.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "٫", with: ".")
    }

    static func distanceKm(from label: String) -> Double {
        let allowed = CharacterSet.decimalDigits.union(CharacterSet(charactersIn: "."))
        let token = normalizedDistance(label)
            .components(separatedBy: allowed.inverted)
            .first { !$0.isEmpty } ?? ""
        return Double(token) ?? 0
    }

    /// Planned distance a workout actually contributes to a weekly total.
    /// Interval notation ("8 x 400m") is expanded via the WP-43 S4 parser
    /// instead of counting its leading digit as kilometers; labels that carry
    /// no distance at all ("45 min", "Rest") contribute zero.
    static func plannedDistanceKm(from label: String) -> Double {
        if let parsed = StructuredWorkoutFactory.parseIntervalReps(from: label) {
            let parts = parsed.repDistance.split(separator: " ")
            if let value = parts.first.flatMap({ Double($0) }) {
                let unit = parts.count > 1 ? String(parts[1]) : "m"
                let repKm = unit == "km" ? value : value / 1_000
                return Double(parsed.reps) * repKm
            }
            return 0
        }
        guard label.localizedCaseInsensitiveContains("km") else { return 0 }
        return distanceKm(from: label)
    }

    static func isWorkout(_ workout: WorkoutSummary) -> Bool {
        distanceKm(from: workout.distance) > 0 || !workout.distance.localizedCaseInsensitiveContains("rest")
    }
}

struct TodayWorkoutDisplayModel {
    var workoutType: String
    var title: String
    var distance: String
    var targetPace: String
    var duration: String
    var intensity: String
    var weekLabel: String
    var steps: [WorkoutStep]

    static func make(
        recommendation: TodayRecommendation,
        workout: WorkoutSummary,
        plan: TrainingPlanSnapshot? = nil,
        calendar: Calendar = .current
    ) -> TodayWorkoutDisplayModel {
        let pace = StructuredWorkoutFactory.derivedPaceLabel(workout: workout)
            ?? normalizedPace(recommendation.pace)
        let steps = StructuredWorkoutFactory.makeSteps(for: workout) ?? []
        return TodayWorkoutDisplayModel(
            workoutType: "\(workout.kind.rawValue.uppercased()) · OUTDOOR",
            title: workout.title.isEmpty ? recommendation.workoutTitle : workout.title,
            distance: workout.distance.isEmpty || workout.distance == "Rest" ? recommendation.distance : workout.distance,
            targetPace: pace,
            duration: durationLabel(workout: workout, pace: pace),
            intensity: workout.intensity?.isEmpty == false ? workout.intensity! : fallbackIntensity(for: workout.kind),
            weekLabel: weekLabel(for: workout, plan: plan, calendar: calendar),
            steps: steps
        )
    }

    private static func normalizedPace(_ pace: String) -> String {
        let trimmed = pace.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "--:--" || trimmed.localizedCaseInsensitiveContains("gps") {
            return "6:10 /km"
        }
        return trimmed.contains("/km") ? trimmed : "\(trimmed) /km"
    }

    private static func durationLabel(workout: WorkoutSummary, pace: String) -> String {
        if let minutes = workout.durationMinutes, minutes > 0 {
            return "~\(minutes) min"
        }
        let distance = PlanPresentationModels.distanceKm(from: workout.distance)
        let secondsPerKm = paceSecondsPerKm(from: pace)
        if distance > 0, secondsPerKm > 0 {
            return "~\(Int((distance * Double(secondsPerKm) / 60).rounded())) min"
        }
        switch workout.kind {
        case .tempo, .intervals: return "~50 min"
        case .long: return "~75 min"
        case .recovery: return "~30 min"
        default: return "~45 min"
        }
    }

    private static func paceSecondsPerKm(from pace: String) -> Int {
        let parts = pace
            .components(separatedBy: CharacterSet.decimalDigits.inverted)
            .filter { !$0.isEmpty }
        guard parts.count >= 2, let minutes = Int(parts[0]), let seconds = Int(parts[1]) else { return 0 }
        return minutes * 60 + seconds
    }

    // WP-44 S3: intensity vocabulary is single-sourced — this mapper used to say
    // "Zone 2" while the workout card said "Easy" for the same workout.
    private static func fallbackIntensity(for kind: WorkoutKind) -> String {
        TrainingMetrics.effortLabel(for: kind)
    }

    // WP-44 S3 (review fix): with a plan, the week number comes from the single
    // accessor — the digit-extraction path never fired (the only trainingPhase
    // value the repo assigns is "base", no digits) and the weekOfMonth fallback
    // was a week-of-MONTH (resets monthly), so the breakdown sheet routinely
    // disagreed with every surface that shows the real plan week.
    private static func weekLabel(for workout: WorkoutSummary, plan: TrainingPlanSnapshot?, calendar: Calendar) -> String {
        if let plan {
            let week = TrainingMetrics.currentWeekNumber(
                planStartDate: plan.startDate,
                totalWeeks: plan.totalWeeks,
                now: workout.scheduledDate,
                calendar: calendar
            )
            return "Week \(week)"
        }
        if let phase = workout.trainingPhase,
           let number = phase.components(separatedBy: CharacterSet.decimalDigits.inverted).first(where: { !$0.isEmpty }) {
            return "Week \(number)"
        }
        return "Week \(calendar.component(.weekOfMonth, from: workout.scheduledDate))"
    }
}

private extension DateFormatter {
    static func shortMonthUpper(calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = calendar.locale ?? .current
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "MMM"
        return formatter
    }
}
