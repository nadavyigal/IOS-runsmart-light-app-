import Foundation
import SwiftUI
import CoreLocation

enum RunSmartTab: String, CaseIterable, Identifiable {
    case today = "Today"
    case plan = "Plan"
    case run = "Run"
    case report = "Report"
    /// Human-coach tab (Coach Mode). Only shown to users with a `coach_profiles` row.
    case coach = "Coach"
    case profile = "Profile"

    var id: String { rawValue }

    /// Tabs shown in the tab bar. Everyone gets five (P4.1).
    /// A coach with no plan of their own sees Athletes (`.coach`) where Plan sits.
    /// A coach with their own plan keeps Plan and reaches athletes from its Athletes segment.
    static func visibleTabs(isCoach: Bool, coachHasOwnPlan: Bool = false,
                            coachModeEnabled: Bool = RunSmartFeatures.coachModeEnabled) -> [RunSmartTab] {
        let athletesReplacePlan = coachModeEnabled && isCoach && !coachHasOwnPlan
        return allCases.compactMap { tab in
            switch tab {
            case .plan: athletesReplacePlan ? .coach : .plan
            case .coach: nil
            default: tab
            }
        }
    }

    /// The tab bar label. The coach's athlete tab is called Athletes.
    var title: String { self == .coach ? "Athletes" : rawValue }

    var symbol: String {
        switch self {
        case .today: "sun.max"
        case .plan: "calendar"
        case .run: "figure.run"
        case .report: "chart.xyaxis.line"
        case .coach: "person.2"
        case .profile: "person"
        }
    }

    var filledSymbol: String {
        switch self {
        case .today: "sun.max.fill"
        case .plan: "calendar.badge.clock"
        case .run: "figure.run.circle.fill"
        case .report: "chart.xyaxis.line"
        case .coach: "person.2.fill"
        case .profile: "person.fill"
        }
    }
}

enum WorkoutKind: String, Hashable {
    case easy = "Easy Run"
    case intervals = "Intervals"
    case tempo = "Tempo Run"
    case hills = "Hills"
    case strength = "Strength"
    case recovery = "Recovery"
    case long = "Long Run"
    case race = "Race"
    case parkrun = "parkrun"

    var symbol: String {
        switch self {
        case .easy, .intervals, .tempo, .long, .race, .parkrun: "figure.run"
        case .hills: "mountain.2"
        case .strength: "dumbbell"
        case .recovery: "heart"
        }
    }
}

struct RunnerProfile {
    var name: String
    var goal: String
    var streak: String
    var level: String
    var totalRuns: Int
    var totalDistance: Int
    var totalTime: String
}

struct WorkoutSummary: Identifiable, Hashable {
    let id: UUID
    var scheduledDate: Date
    var planID: UUID?
    var weekday: String
    var date: String
    var kind: WorkoutKind
    var title: String
    var distance: String
    var detail: String
    var isToday: Bool
    var isComplete: Bool
    var durationMinutes: Int?
    var targetPaceSecondsPerKm: Int?
    var intensity: String?
    var trainingPhase: String?
    var workoutStructure: String?
    var adjustedAt: Date?
    var adjustedReason: String?
    /// C8.5: a coach-set row (`workouts.locked`). The athlete can't amend, move, remove or swap it here.
    var coachLocked: Bool = false
    /// C8.2: the coach created this row (`source = 'coach'`, not edited from an AI workout). Shows "From {Coach}".
    var coachCreated: Bool = false
    /// C8.4: a RunSmart workout the coach changed. Shows "Edited by {Coach}" (permanent, G7).
    var coachEdited: Bool = false
    /// C8.4 AC3: the coach deleted this day's workout. Shows "Rest (from {Coach})".
    var coachRest: Bool = false
    /// C8.4 AC7: when the coach row last changed (`workouts.updated_at`), for the 48 h "Updated" pill.
    var coachUpdatedAt: Date?
    /// C8.15: `workouts.coach_revision`, sent back as the revision the athlete saw. Nil before Batch C.
    var coachRevision: Int?
    /// C8.15: "skipped" or "moved" when the athlete changed a coach-set row ("Changed by you").
    var athleteChange: String?

    /// C8.4 AC7: the pill shows for 48 h after a change, on a row not yet run.
    func showsCoachUpdatedPill(now: Date = .now) -> Bool {
        // C8.15: the athlete's own skip or move also bumps updated_at; that is not a coach update.
        guard coachLocked, !isComplete, athleteChange == nil, let coachUpdatedAt else { return false }
        let age = now.timeIntervalSince(coachUpdatedAt)
        return age >= -300 && age < 48 * 3600
    }
}

struct TrainingGoalRequest: Hashable {
    var displayName: String
    var goal: String
    var experience: String
    var age: Int? = nil
    var averageWeeklyDistanceKm: Double? = nil
    var trainingDataSource: TrainingDataSource? = nil
    var weeklyRunDays: Int
    var preferredDays: [String]
    var coachingTone: String
    var targetDate: Date
    var challenge: TrainingChallengeContext? = nil
    /// Group-plan joins set the coach's distance slug. Nil keeps the goal-text inference.
    var explicitTargetDistance: String? = nil
    /// Nil starts the plan today. Set only when a group race is more than 16 weeks out.
    var planStartDate: Date? = nil
    /// Nil asks the generator for weeks-until-race, capped at 16, as Build my plan does.
    var planWeekCount: Int? = nil
    /// Pins group-plan replacement to the athlete who confirmed it.
    var groupPlanAthleteID: UUID? = nil

    /// Builds the post-onboarding plan request from a profile, applying the same
    /// safe fallbacks everywhere. Shared by onboarding completion and the
    /// inline Today/Plan retry (WP-43 S1) so both regenerate identically.
    static func onboardingDefault(from profile: OnboardingProfile, now: Date = Date()) -> TrainingGoalRequest {
        TrainingGoalRequest(
            displayName: profile.displayName,
            goal: profile.goal.isEmpty ? "build a running habit" : profile.goal,
            experience: profile.experience.isEmpty ? "beginner" : profile.experience,
            age: profile.age,
            averageWeeklyDistanceKm: profile.averageWeeklyDistanceKm,
            trainingDataSource: profile.trainingDataSource,
            weeklyRunDays: profile.weeklyRunDays > 0 ? profile.weeklyRunDays : 3,
            preferredDays: profile.preferredDays.isEmpty ? ["Mon", "Wed", "Sat"] : profile.preferredDays,
            coachingTone: profile.coachingTone.isEmpty ? "Motivating" : profile.coachingTone,
            targetDate: now.addingTimeInterval(21 * 24 * 3600)
        )
    }
}

struct TrainingChallengeContext: Hashable {
    var slug: String?
    var name: String
    var category: String
    var difficulty: String?
    var durationDays: Int
    var workoutPattern: String?
    var coachTone: String?
    var targetAudience: String?
    var promise: String?
}

struct WorkoutPatch: Hashable {
    var scheduledDate: Date?
    var kind: WorkoutKind?
    var distanceKm: Double?
    var durationMinutes: Int?
    var targetPaceSecondsPerKm: Int?
    var notes: String?
    var workoutStructure: String?

    init(
        scheduledDate: Date? = nil,
        kind: WorkoutKind? = nil,
        distanceKm: Double? = nil,
        durationMinutes: Int? = nil,
        targetPaceSecondsPerKm: Int? = nil,
        notes: String? = nil,
        workoutStructure: String? = nil
    ) {
        self.scheduledDate = scheduledDate
        self.kind = kind
        self.distanceKm = distanceKm
        self.durationMinutes = durationMinutes
        self.targetPaceSecondsPerKm = targetPaceSecondsPerKm
        self.notes = notes
        self.workoutStructure = workoutStructure
    }
}

struct TrainingPlanSnapshot: Identifiable {
    let id: UUID
    var title: String
    var startDate: Date
    var endDate: Date
    var totalWeeks: Int
    var planType: String
}

struct TodayRecommendation {
    var readiness: Int
    var readinessLabel: String
    var workoutTitle: String
    var distance: String
    var pace: String
    var elevation: String
    var coachMessage: String
    var weeklyProgress: String = "--"
    var streak: String = "--"
    var recovery: String = "--"
    var hrv: String = "--"
    var rationale: String? = nil
    var safetyExplanation: SafetyExplanation? = nil
}

enum SafetyExplanationKind: String, Hashable {
    case readinessGate
    case lowBodyBattery
    case lowHRV
    case restAdvised
}

struct SafetyExplanation: Hashable {
    var kind: SafetyExplanationKind
    var headline: String
    var coachVoice: String
    var evidence: String
    var action: String?
}

enum TodayResolvedStateKind: Hashable {
    case plannedToday
    case completedToday
    case upNext
    case restDay
    case noPlan
}

struct TodayResolvedState: Hashable {
    var kind: TodayResolvedStateKind
    var primaryWorkout: WorkoutSummary
    var completedRun: RecordedRun?
    var upNextWorkout: WorkoutSummary?

    var showsStartAction: Bool {
        kind == .plannedToday || kind == .upNext
    }

    var showsTodayRoute: Bool {
        kind == .plannedToday
    }

    var headline: String {
        switch kind {
        case .completedToday:
            return "Run complete today"
        case .upNext:
            return "Up next"
        case .restDay:
            return "Recovery today"
        case .noPlan:
            return "Today"
        case .plannedToday:
            return "Today's Workout"
        }
    }

    var primaryActionTitle: String {
        switch kind {
        case .completedToday:
            return "Review Report"
        case .plannedToday:
            return "Start Workout"
        case .upNext:
            return "Start Next Run"
        default:
            return "Ask Coach"
        }
    }

    /// WP-44 S5: "what should I do today?" must always have an answer (audit §7).
    /// A rest day used to render only whatever thin detail the plan row carried;
    /// now it answers with explicit recovery guidance.
    static let restDayRecoveryGuidance = [
        "10 minutes of easy mobility or stretching",
        "An easy 20 to 30 minute walk keeps blood flowing",
        "Prioritize sleep and hydration. Recovery is where training lands",
    ]

    var restDayGuidance: [String]? {
        guard kind == .restDay else { return nil }
        return Self.restDayRecoveryGuidance
    }

    static func make(
        recommendation: TodayRecommendation,
        weekWorkouts: [WorkoutSummary],
        nextWorkouts: [WorkoutSummary],
        recentRuns: [RecordedRun],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> TodayResolvedState {
        let plannedWorkouts = PlanExplanation.uniqueWorkoutsForTodayState([weekWorkouts, nextWorkouts])
        let startOfToday = calendar.startOfDay(for: now)
        let sameDayRun = recentRuns
            .filter { calendar.isDate($0.startedAt, inSameDayAs: now) && $0.distanceMeters > 0 }
            .sorted { $0.startedAt > $1.startedAt }
            .first
        let completedTodayWorkout = plannedWorkouts
            .filter { $0.isComplete && calendar.isDate($0.scheduledDate, inSameDayAs: now) && isWorkout($0) }
            .sorted { $0.scheduledDate > $1.scheduledDate }
            .first
        let plannedTodayWorkout = plannedWorkouts
            .filter { !$0.isComplete && calendar.isDate($0.scheduledDate, inSameDayAs: now) && isWorkout($0) }
            .sorted { $0.scheduledDate < $1.scheduledDate }
            .first
        let futureWorkout = plannedWorkouts
            .filter { !$0.isComplete && isWorkout($0) && calendar.startOfDay(for: $0.scheduledDate) > startOfToday }
            .sorted { $0.scheduledDate < $1.scheduledDate }
            .first
        let todayRest = plannedWorkouts.first {
            calendar.isDate($0.scheduledDate, inSameDayAs: now) && !isWorkout($0)
        }

        if let sameDayRun {
            return TodayResolvedState(
                kind: .completedToday,
                primaryWorkout: completedTodayWorkout ?? workoutSummary(for: sameDayRun, recommendation: recommendation, calendar: calendar),
                completedRun: sameDayRun,
                upNextWorkout: futureWorkout
            )
        }

        if let completedTodayWorkout {
            return TodayResolvedState(
                kind: .completedToday,
                primaryWorkout: completedTodayWorkout,
                completedRun: nil,
                upNextWorkout: futureWorkout
            )
        }

        if let plannedTodayWorkout {
            return TodayResolvedState(kind: .plannedToday, primaryWorkout: plannedTodayWorkout, completedRun: nil, upNextWorkout: futureWorkout)
        }

        if let todayRest {
            return TodayResolvedState(kind: .restDay, primaryWorkout: todayRest, completedRun: nil, upNextWorkout: futureWorkout)
        }

        if let futureWorkout {
            return TodayResolvedState(kind: .upNext, primaryWorkout: futureWorkout, completedRun: nil, upNextWorkout: futureWorkout)
        }

        return TodayResolvedState(kind: .noPlan, primaryWorkout: fallbackWorkout(recommendation: recommendation, now: now), completedRun: nil, upNextWorkout: nil)
    }

    private static func workoutSummary(
        for run: RecordedRun,
        recommendation: TodayRecommendation,
        calendar: Calendar
    ) -> WorkoutSummary {
        let distanceKm = run.distanceMeters / 1_000
        return WorkoutSummary(
            id: run.id,
            scheduledDate: run.startedAt,
            planID: nil,
            weekday: "",
            date: "",
            kind: .easy,
            title: "Run complete today",
            distance: String(format: "%.1f km", distanceKm),
            detail: recommendation.coachMessage,
            isToday: true,
            isComplete: true,
            durationMinutes: run.movingTimeSeconds > 0 ? Int((run.movingTimeSeconds / 60).rounded()) : nil,
            targetPaceSecondsPerKm: run.averagePaceSecondsPerKm > 0 ? Int(run.averagePaceSecondsPerKm.rounded()) : nil,
            intensity: nil,
            trainingPhase: nil,
            workoutStructure: nil
        )
    }

    private static func fallbackWorkout(recommendation: TodayRecommendation, now: Date) -> WorkoutSummary {
        WorkoutSummary(
            id: UUID(),
            scheduledDate: now,
            planID: nil,
            weekday: "",
            date: "",
            kind: .easy,
            title: recommendation.workoutTitle,
            distance: recommendation.distance,
            detail: recommendation.coachMessage,
            isToday: true,
            isComplete: false
        )
    }

    private static func isWorkout(_ workout: WorkoutSummary) -> Bool {
        distanceKm(from: workout.distance) > 0 || !workout.distance.localizedCaseInsensitiveContains("rest")
    }

    private static func distanceKm(from label: String) -> Double {
        let allowed = CharacterSet.decimalDigits.union(CharacterSet(charactersIn: "."))
        let token = label
            .components(separatedBy: allowed.inverted)
            .first { !$0.isEmpty } ?? ""
        return Double(token) ?? 0
    }
}

enum PlanExplanationTrigger: String, Hashable {
    case normal
    case completedRun = "completed_run"
    case missedWorkout = "missed_workout"
    case extraRun = "extra_run"
    case lowRecovery = "low_recovery"
    case importedActivity = "imported_activity"
    case manualEdit = "manual_edit"

    var displayName: String {
        switch self {
        case .normal: "Plan is on track"
        case .completedRun: "Recent run logged"
        case .missedWorkout: "Missed workout"
        case .extraRun: "Extra run added"
        case .lowRecovery: "Low recovery"
        case .importedActivity: "Imported activity"
        case .manualEdit: "Manual edit"
        }
    }
}

enum PlanExplanationSource: String, Hashable {
    case heuristic
    case ai = "AI"
    case fallback

    /// User-facing label only. The raw enum stays for logic/analytics — these
    /// strings render on Today next to the trigger (e.g. "Imported activity ·
    /// Heuristic"), which is developer vocabulary a runner should never see
    /// (audit §4 Risk 10 / §10 B12, WP-43 S5).
    var displayName: String {
        switch self {
        case .heuristic: "Based on your plan"
        case .ai: "Coach analysis"
        case .fallback: "Quick take"
        }
    }
}

struct PlanExplanation: Hashable {
    var trigger: PlanExplanationTrigger
    var evidence: String
    var recommendation: String
    var action: String?
    var source: PlanExplanationSource

    var isOnTrack: Bool {
        trigger == .normal || trigger == .completedRun || trigger == .importedActivity || trigger == .manualEdit
    }

    static func make(
        activePlan: TrainingPlanSnapshot?,
        todayWorkout: WorkoutSummary?,
        weekWorkouts: [WorkoutSummary],
        nextWorkouts: [WorkoutSummary],
        recentRuns: [RecordedRun],
        recovery: RecoverySnapshot,
        recommendation: TodayRecommendation,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> PlanExplanation {
        let plannedWorkouts = uniqueWorkouts([weekWorkouts, nextWorkouts])
        let hasPlan = activePlan != nil || !plannedWorkouts.isEmpty
        let latestRun = recentRuns.sorted { $0.startedAt > $1.startedAt }.first
        let recentRun = latestRun.flatMap { run -> (RecordedRun, Int)? in
            guard let daysAgo = calendar.dateComponents([.day], from: calendar.startOfDay(for: run.startedAt), to: calendar.startOfDay(for: now)).day else { return nil }
            return (run, daysAgo)
        }
        let missedWorkout = plannedWorkouts
            .filter { workout in
                !workout.isComplete &&
                isWorkout(workout) &&
                calendar.startOfDay(for: workout.scheduledDate) < calendar.startOfDay(for: now)
            }
            .sorted { $0.scheduledDate > $1.scheduledDate }
            .first
        let resolvedTodayWorkout = todayWorkout ?? plannedWorkouts.first(where: { calendar.isDate($0.scheduledDate, inSameDayAs: now) })
        let isRestDay = resolvedTodayWorkout.map { !isWorkout($0) } ?? isRestRecommendation(recommendation)

        if !hasPlan {
            return PlanExplanation(
                trigger: .normal,
                evidence: "No active training plan is loaded yet.",
                recommendation: "Start with an easy run or set a goal so Coach can explain a specific workout.",
                action: "Set a goal",
                source: .fallback
            )
        }

        if isLowRecovery(recovery, recommendation: recommendation) {
            return PlanExplanation(
                trigger: .lowRecovery,
                evidence: lowRecoveryEvidence(recovery, recommendation: recommendation),
                recommendation: "Keep today easy, shorten the session, or use the planned rest day.",
                action: "Amend workout",
                source: .heuristic
            )
        }

        if let (run, daysAgo) = recentRun, daysAgo == 0 {
            let runLabel = runDistanceLabel(run)
            if run.source != .runSmart {
                return PlanExplanation(
                    trigger: .importedActivity,
                    evidence: "Imported \(runLabel) from \(run.source.displayName) today.",
                    recommendation: isRestDay ? "That load supports keeping today as recovery." : "Coach is counting today's imported activity before nudging the rest of the plan.",
                    action: nil,
                    source: .heuristic
                )
            }

            return PlanExplanation(
                trigger: .completedRun,
                evidence: "Today's \(runLabel) run is already in your training history.",
                recommendation: isRestDay ? "Today can stay as recovery." : "The plan can stay steady unless recovery changes.",
                action: nil,
                source: .heuristic
            )
        }

        if let missedWorkout {
            return PlanExplanation(
                trigger: .missedWorkout,
                evidence: "You still have \(missedWorkout.title) from \(relativeDayLabel(missedWorkout.scheduledDate, now: now, calendar: calendar)).",
                recommendation: "No stress. Move it forward only if your legs feel fresh; otherwise keep the week gentle.",
                action: "Reschedule",
                source: .heuristic
            )
        }

        if let (run, daysAgo) = recentRun, daysAgo <= 2 {
            let runLabel = runDistanceLabel(run)
            if run.source != .runSmart {
                return PlanExplanation(
                    trigger: .importedActivity,
                    evidence: "Imported \(runLabel) from \(run.source.displayName) \(relativeRunLabel(daysAgo: daysAgo)).",
                    recommendation: isRestDay ? "That load supports keeping today as recovery." : "Coach is keeping today conservative because that imported activity already counts.",
                    action: nil,
                    source: .heuristic
                )
            }

            if let today = resolvedTodayWorkout, !calendar.isDate(run.startedAt, inSameDayAs: today.scheduledDate) {
                return PlanExplanation(
                    trigger: .extraRun,
                    evidence: "You added a \(runLabel) run \(relativeRunLabel(daysAgo: daysAgo)) outside the planned slot.",
                    recommendation: "Keep the next workout controlled so weekly load does not jump.",
                    action: "Review plan",
                    source: .heuristic
                )
            }

            return PlanExplanation(
                trigger: .completedRun,
                evidence: "Recent \(runLabel) run is already in your training history.",
                recommendation: isRestDay ? "Today can stay as recovery." : "The plan can stay steady unless recovery changes.",
                action: nil,
                source: .heuristic
            )
        }

        if let (run, daysAgo) = recentRun, run.source != .runSmart {
            return PlanExplanation(
                trigger: .importedActivity,
                evidence: "An older \(runDistanceLabel(run)) \(run.source.displayName) activity is available from \(daysAgo) days ago.",
                recommendation: "It informs your background load, but it is old enough that today stays based on the current plan.",
                action: nil,
                source: .heuristic
            )
        }

        if isRestDay {
            return PlanExplanation(
                trigger: .normal,
                evidence: "No run is scheduled for today.",
                recommendation: "Use the rest day to absorb the week and keep the next workout higher quality.",
                action: nil,
                source: .heuristic
            )
        }

        let workoutTitle = resolvedTodayWorkout?.title ?? recommendation.workoutTitle
        let workoutDistance = resolvedTodayWorkout?.distance ?? recommendation.distance
        return PlanExplanation(
            trigger: .normal,
            evidence: "\(workoutTitle) \(workoutDistance) matches your current plan and available recovery signals.",
            recommendation: "Run it as planned and keep the effort honest.",
            action: nil,
            source: .heuristic
        )
    }

    private static func isLowRecovery(_ recovery: RecoverySnapshot, recommendation: TodayRecommendation) -> Bool {
        let recoveryText = [recovery.hrv, recovery.sleep, recovery.recommendation, recommendation.readinessLabel, recommendation.recovery, recommendation.hrv]
            .joined(separator: " ")
            .lowercased()
        let stressText = recovery.stress.lowercased()
        return (recovery.readiness > 0 && recovery.readiness < 45) ||
            (recovery.bodyBattery > 0 && recovery.bodyBattery < 35) ||
            // 0 is the "no data" sentinel (ReadinessScore), not a low score.
            (recommendation.readiness > 0 && recommendation.readiness < 45) ||
            stressText.contains("high") ||
            stressText.contains("elevated") ||
            recoveryText.contains("low") ||
            recoveryText.contains("lower") ||
            recoveryText.contains("tired")
    }

    private static func lowRecoveryEvidence(_ recovery: RecoverySnapshot, recommendation: TodayRecommendation) -> String {
        if recovery.readiness > 0 {
            return "Recovery readiness is \(recovery.readiness) and Coach sees \(recovery.hrv.lowercased()) HRV."
        }
        if recovery.bodyBattery > 0 {
            return "Body battery is \(recovery.bodyBattery) with \(recovery.hrv.lowercased()) HRV."
        }
        if recommendation.readiness > 0 {
            return "Today's readiness is \(recommendation.readiness) (\(recommendation.readinessLabel))."
        }
        return "Coach sees low recovery signals today."
    }

    private static func isRestRecommendation(_ recommendation: TodayRecommendation) -> Bool {
        let joined = "\(recommendation.workoutTitle) \(recommendation.distance)".lowercased()
        return joined.contains("rest") || joined.contains("--")
    }

    private static func uniqueWorkouts(_ collections: [[WorkoutSummary]]) -> [WorkoutSummary] {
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

    static func uniqueWorkoutsForTodayState(_ collections: [[WorkoutSummary]]) -> [WorkoutSummary] {
        uniqueWorkouts(collections)
    }

    private static func isWorkout(_ workout: WorkoutSummary) -> Bool {
        distanceKm(from: workout.distance) > 0 || !workout.distance.localizedCaseInsensitiveContains("rest")
    }

    private static func distanceKm(from label: String) -> Double {
        let allowed = CharacterSet.decimalDigits.union(CharacterSet(charactersIn: "."))
        let token = label
            .components(separatedBy: allowed.inverted)
            .first { !$0.isEmpty } ?? ""
        return Double(token) ?? 0
    }

    private static func runDistanceLabel(_ run: RecordedRun) -> String {
        String(format: "%.1f km", run.distanceMeters / 1_000)
    }

    private static func relativeRunLabel(daysAgo: Int) -> String {
        if daysAgo == 0 { return "today" }
        if daysAgo == 1 { return "yesterday" }
        return "\(daysAgo) days ago"
    }

    private static func relativeDayLabel(_ date: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if days == 1 { return "yesterday" }
        if days > 1 { return "\(days) days ago" }
        return "earlier today"
    }
}

struct MetricTile: Identifiable {
    let id = UUID()
    var title: String
    var value: String
    var unit: String
    var symbol: String
    var tint: Color
}

struct CoachMessage: Identifiable {
    let id = UUID()
    var text: String
    var time: String
    var isUser: Bool
}

enum CoachEntryPoint: String, CaseIterable, Identifiable, Hashable {
    case today
    case plan
    case run
    case report
    case profile

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .today: "Today"
        case .plan: "Plan"
        case .run: "Run"
        case .report: "Report"
        case .profile: "Profile"
        }
    }

    var contextLabel: String {
        "\(displayName) context"
    }

    init(label: String) {
        let normalized = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "plan", "workout", "training plan":
            self = .plan
        case "run", "post-run", "post run":
            self = .run
        case "report", "reports", "progress":
            self = .report
        case "profile", "settings":
            self = .profile
        default:
            self = .today
        }
    }
}

struct TrainingContextSnapshot: Hashable {
    var generatedAt: Date
    var entryPoint: CoachEntryPoint
    var runner: TrainingContextRunnerSummary
    var today: TrainingContextTodaySummary
    var plan: TrainingContextPlanSummary
    var recovery: TrainingContextRecoverySummary
    var wellness: TrainingContextWellnessSummary
    var activity: TrainingContextActivitySummary
    var routes: [TrainingContextRouteSummary]
    var reports: [TrainingContextReportSummary]
    var limitations: [String]

    var contextChips: [String] {
        var chips: [String] = []
        if today.readiness > 0 { chips.append("Readiness \(today.readiness)") }
        if let title = plan.activePlanTitle, !title.isEmpty { chips.append(title) }
        if activity.recentRunCount > 0 { chips.append("\(activity.recentRunCount) recent runs") }
        if !routes.isEmpty { chips.append("\(routes.count) routes") }
        if !reports.isEmpty { chips.append("\(reports.count) reports") }
        return chips.isEmpty ? ["Limited context"] : chips
    }
}

struct TrainingContextRunnerSummary: Hashable {
    var name: String
    var goal: String
    var level: String
    var streak: String
    var totalRuns: Int
    var totalDistanceKm: Int
    var totalTime: String
}

struct TrainingContextTodaySummary: Hashable {
    var readiness: Int
    var readinessLabel: String
    var workoutTitle: String
    var distance: String
    var pace: String
    var coachMessage: String
    var weeklyProgress: String
    var recovery: String
    var hrv: String
}

struct TrainingContextPlanSummary: Hashable {
    var activePlanTitle: String?
    var planType: String?
    var totalWeeks: Int?
    var weeklyWorkoutCount: Int
    var upcomingWorkouts: [TrainingContextWorkoutSummary]
}

struct TrainingContextWorkoutSummary: Identifiable, Hashable {
    var id: UUID
    var scheduledDate: Date
    var title: String
    var kind: WorkoutKind
    var distance: String
    var detail: String
    var isToday: Bool
    var isComplete: Bool
}

struct TrainingContextRecoverySummary: Hashable {
    var readiness: Int
    var bodyBattery: Int
    var sleep: String
    var hrv: String
    var stress: String
    var recommendation: String
}

struct TrainingContextWellnessSummary: Hashable {
    var calories: String
    var hydration: String
    var soreness: String
    var mood: String
    var checkInStatus: String
}

struct TrainingContextActivitySummary: Hashable {
    var recentRunCount: Int
    var recentRuns: [TrainingContextRunSummary]
    var sources: [String]
    var averageWeeklyDistanceKm: Double?
}

struct TrainingContextRunSummary: Identifiable, Hashable {
    var id: UUID
    var source: RunSmartDataSource
    var startedAt: Date
    var distanceKm: Double
    var movingTimeSeconds: TimeInterval
    var paceLabel: String
    var averageHeartRateBPM: Int?
    var hasRoute: Bool
    var routePointCount: Int
}

struct TrainingContextRouteSummary: Identifiable, Hashable {
    var id: String
    var name: String
    var distanceKm: Double
    var elevationGainMeters: Int
    var estimatedDurationMinutes: Int
    var kind: RouteKind
    var recommendationReason: String?
    var isFavorite: Bool
    var hasGeometry: Bool
}

struct TrainingContextReportSummary: Identifiable, Hashable {
    var id: String
    var title: String
    var dateLabel: String
    var distance: String
    var pace: String
    var score: Int
    var insight: String
    var hasGeneratedReport: Bool
}

struct Achievement: Identifiable {
    let id = UUID()
    var title: String
    var subtitle: String
    var symbol: String
    var tint: Color
}

enum RunSmartDataSource: String, Codable {
    case runSmart = "RunSmart"
    case garmin = "Garmin"
    case healthKit = "HealthKit"

    /// Label shown to a person. `rawValue` stays the stored and keyed value.
    var displayName: String {
        switch self {
        case .runSmart: RunSmartBrand.appName
        case .garmin, .healthKit: rawValue
        }
    }
}

struct RunRoutePoint: Identifiable, Codable, Hashable {
    var id = UUID()
    var latitude: Double
    var longitude: Double
    var timestamp: Date
    var horizontalAccuracy: Double
    var altitude: Double?
    /// True on the first accepted point after a pause (or a recovered-run resume).
    /// Distance and time between the previous point and this one are never counted.
    /// Optional so stored runs and Health imports without the field still decode.
    var startsNewSegment: Bool? = nil

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// A single completed kilometer split, computed from real GPS route-point
/// timestamps and distances (see `RunRecorder.kilometerSplits(from:)`) — never
/// synthesized. `km` is only present once the recorded route actually crosses
/// that kilometer boundary.
struct KilometerSplit: Identifiable, Equatable {
    var id: Int { km }
    var km: Int
    /// Pace for this split in seconds per kilometer. For a partial split it is
    /// normalized to one kilometer.
    var paceSecondsPerKm: Double
    /// 1000 for a full split; the remaining distance for a partial final split.
    var distanceMeters: Double = 1_000
    var isPartial: Bool = false
}

/// A stretch of a run during which the runner had recording paused.
struct RunPauseInterval: Codable, Hashable, Equatable {
    var start: Date
    var end: Date
}

/// Local-only deferred completion. The selected target is pinned before any backend write.
struct HealthKitCompletionRecovery: Codable, Hashable {
    var ownerID: UUID? = nil
    var targetWorkoutID: UUID? = nil
    var isPending = true
}

struct RecordedRun: Identifiable, Codable, Hashable {
    /// WorkoutKit identity returned by Apple Health. Never inferred from date or distance.
    var plannedWorkoutID: UUID? = nil
    /// Failed association read defers plan completion until a later Health sync.
    var healthPlanLookupFailed: Bool? = nil
    /// Local retry state; cleared only after the backend confirms a Health run upsert.
    var healthUploadPending: Bool? = nil
    /// The account that staged the pending upload. Only that account retries it from the store.
    var healthUploadOwnerID: UUID? = nil
    var healthCompletionRecovery: HealthKitCompletionRecovery? = nil
    var id: UUID
    var providerActivityID: String?
    var consolidatedActivityID: String? = nil
    /// When this run stands for several copies of one activity (for example a RunSmart
    /// recording and its Apple Health copy), the `runs` keys of all of them. A coach's note
    /// on any copy then shows on this run (Story 3.2).
    var mergedSourceKeys: [RunSourceKey]? = nil
    var source: RunSmartDataSource
    var startedAt: Date
    var endedAt: Date
    var distanceMeters: Double
    var movingTimeSeconds: TimeInterval
    var averagePaceSecondsPerKm: Double
    var averageHeartRateBPM: Int?
    var routePoints: [RunRoutePoint]
    var routeMatchResult: RouteMatchResult? = nil
    var rpe: Int? = nil
    var syncedAt: Date?
    /// Garmin device model (e.g. "Garmin Forerunner 265"), when known. Required for the
    /// "Garmin [device model]" attribution on Garmin-sourced rows per brand guidelines.
    var sourceDeviceName: String? = nil
    /// Pauses recorded by RunSmart during the run. Nil for runs imported from Garmin or Health.
    var pauseIntervals: [RunPauseInterval]? = nil
    /// On-device estimate of active running energy; nil when weight was unavailable.
    var estimatedActiveKilocalories: Double? = nil
    /// Runner-edited or planned-workout title. Nil falls back to `RunTitle.defaultTitle`. Optional so stored runs decode.
    var title: String? = nil
    /// Free-text notes the runner adds on the post-run summary. Local only. Optional so stored runs decode.
    var notes: String? = nil
    /// Strava activity id once the run is on Strava. Local only; set by the Strava upload so it is never sent twice. Optional so stored runs decode.
    var stravaActivityID: Int? = nil
    /// Apple Health source app (bundle id and its class) for a HealthKit run. Local and analytics
    /// only: never uploaded (DBRunInsert does not read it) and never shown; HealthKit rows are
    /// always attributed to "Apple Health". Optional so stored runs decode.
    var healthSourceBundleID: String? = nil
    var healthSourceApp: HealthKitSourceApp? = nil
}

extension RecordedRun {
    /// Fields only the runner or the Strava upload set on this device. A provider re-sync or a
    /// stale copy carries nothing for them, so the stored values win when both exist.
    func keepingLocalFields(from stored: RecordedRun?) -> RecordedRun {
        guard let stored else { return self }
        var merged = self
        merged.rpe = stored.rpe ?? rpe
        merged.title = stored.title ?? title
        merged.notes = stored.notes ?? notes
        merged.stravaActivityID = stored.stravaActivityID ?? stravaActivityID
        merged.plannedWorkoutID = plannedWorkoutID ?? stored.plannedWorkoutID
        merged.healthPlanLookupFailed = healthPlanLookupFailed ?? stored.healthPlanLookupFailed
        merged.healthUploadPending = stored.healthUploadPending ?? healthUploadPending
        merged.healthUploadOwnerID = healthUploadOwnerID ?? stored.healthUploadOwnerID
        merged.healthCompletionRecovery = stored.healthCompletionRecovery ?? healthCompletionRecovery
        return merged
    }
}

/// Title rules for the post-run summary. Pure so they can be tested without a view.
enum RunTitle {
    static let maximumTitleLength = 80
    static let maximumNotesLength = 2_000

    /// Planned workout title when there is one, else "Morning/Afternoon/Evening/Night Run" from the start time.
    static func defaultTitle(startedAt: Date, plannedTitle: String? = nil, calendar: Calendar = .current) -> String {
        if let planned = normalized(plannedTitle, limit: maximumTitleLength) { return planned }
        let hour = calendar.component(.hour, from: startedAt)
        switch hour {
        case 5..<12: return "Morning Run"
        case 12..<17: return "Afternoon Run"
        case 17..<21: return "Evening Run"
        default: return "Night Run"
        }
    }

    static func displayTitle(for run: RecordedRun, calendar: Calendar = .current) -> String {
        defaultTitle(startedAt: run.startedAt, plannedTitle: run.title, calendar: calendar)
    }

    /// Trimmed text, nil when empty, cut to `limit` characters.
    static func normalized(_ text: String?, limit: Int) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(limit))
    }

    /// The title to store after the runner edits the field. Leaving the shown title untouched keeps what is stored;
    /// clearing the field goes back to the default (nil).
    static func updatedTitle(input: String, for run: RecordedRun, calendar: Calendar = .current) -> String? {
        let cleaned = normalized(input, limit: maximumTitleLength)
        if cleaned == displayTitle(for: run, calendar: calendar) { return run.title }
        return cleaned
    }

    static func updatedNotes(input: String) -> String? {
        normalized(input, limit: maximumNotesLength)
    }
}

extension RunRoutePoint {
    /// Total upward altitude change, never counting a climb across a segment start (a pause or
    /// recovered-run resume). Each segment start re-anchors, as `RunRecorder.elevationGainMeters` does.
    static func ascentMeters(in points: [RunRoutePoint]) -> Double {
        var gain = 0.0
        for pair in zip(points, points.dropFirst()) {
            guard pair.1.startsNewSegment != true else { continue }
            if let a = pair.0.altitude, let b = pair.1.altitude, b > a {
                gain += b - a
            }
        }
        return gain
    }
}

enum RunSmartAttribution {
    /// Maps a stored source label for display. Saved reports keep "RunSmart".
    static func displaySourceLabel(_ stored: String) -> String {
        stored == RunSmartDataSource.runSmart.rawValue ? RunSmartDataSource.runSmart.displayName : stored
    }

    /// Maps a stored report title for display. Does not rewrite saved data.
    static func displayReportTitle(_ stored: String) -> String {
        stored == "RunSmart Run Report" ? "\(RunSmartDataSource.runSmart.displayName) Run Report" : stored
    }

    static func sourceLabel(for run: RecordedRun, fallbackGarminDeviceName: String? = nil) -> String {
        guard run.source == .garmin else { return run.source.rawValue }

        if let deviceName = normalizedDeviceName(run.sourceDeviceName) {
            return deviceName
        }

        if let fallback = normalizedDeviceName(fallbackGarminDeviceName) {
            return fallback
        }

        return run.source.rawValue
    }

    /// Person-facing source label. Saved reports keep the stored `rawValue`.
    static func displaySourceLabel(for run: RecordedRun, fallbackGarminDeviceName: String? = nil) -> String {
        displaySourceLabel(sourceLabel(for: run, fallbackGarminDeviceName: fallbackGarminDeviceName))
    }

    static func runReportTitle(for run: RecordedRun, fallbackGarminDeviceName: String? = nil) -> String {
        "\(sourceLabel(for: run, fallbackGarminDeviceName: fallbackGarminDeviceName)) Run Report"
    }

    /// Garmin API Brand Guidelines: plain "Garmin [device model]" label for activity rows, routes, and reports.
    static func garminDeviceLabel(deviceName: String?, fallbackGarminDeviceName: String? = nil) -> String {
        if let normalized = normalizedDeviceName(deviceName) {
            return normalized
        }
        if let fallback = normalizedDeviceName(fallbackGarminDeviceName) {
            return fallback
        }
        return RunSmartDataSource.garmin.rawValue
    }

    private static func normalizedDeviceName(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        if trimmed.localizedCaseInsensitiveCompare("Garmin") == .orderedSame {
            return "Garmin"
        }
        if trimmed.lowercased().hasPrefix("garmin ") {
            let model = trimmed.dropFirst("garmin".count).trimmingCharacters(in: .whitespacesAndNewlines)
            return model.isEmpty ? "Garmin" : "Garmin \(model)"
        }
        return "Garmin \(trimmed)"
    }
}

enum RouteKind: String, Codable, Hashable {
    case past
    case generated
    case saved
    case benchmark
}

struct RouteSuggestion: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var distanceKm: Double
    var elevationGainMeters: Int
    var estimatedDurationMinutes: Int
    var points: [RunRoutePoint]
    var kind: RouteKind
    var recommendationReason: String? = nil
    var savedRouteID: UUID? = nil
    var isFavorite: Bool = false
    /// Plain "Garmin [device model]" attribution for Garmin-sourced route suggestions.
    var sourceAttribution: String? = nil

    var isGarminSourced: Bool {
        id.hasPrefix("garmin-")
    }
}

enum RouteRecommendationUnavailableReason: String, Codable, Hashable {
    case noRoutes
    case noWorkoutDistance
    case noRouteNearWorkout

    nonisolated var title: String {
        switch self {
        case .noRoutes:
            return "No routes ready yet"
        case .noWorkoutDistance:
            return "No planned distance yet"
        case .noRouteNearWorkout:
            return "No close route match"
        }
    }

    nonisolated var message: String {
        switch self {
        case .noRoutes:
            return "Record a GPS run, save a Garmin route, or generate a nearby loop to get coached route picks."
        case .noWorkoutDistance:
            return "Pick a route from your library, or start the run and let GPS record today's path."
        case .noRouteNearWorkout:
            return "Your saved routes are not close to today's workout distance. Choose manually or generate a better fit."
        }
    }
}

struct RouteRecommendation: Codable, Hashable {
    var route: RouteSuggestion?
    var reason: String
    var fitScore: Int
    var warning: String?
    var unavailableReason: RouteRecommendationUnavailableReason?

    var isAvailable: Bool {
        route != nil
    }

    nonisolated static func unavailable(_ reason: RouteRecommendationUnavailableReason) -> RouteRecommendation {
        RouteRecommendation(
            route: nil,
            reason: reason.message,
            fitScore: 0,
            warning: nil,
            unavailableReason: reason
        )
    }
}

// MARK: - Saved Routes & Benchmarks

enum RouteSource: String, Codable, Hashable {
    case recorded
    case garmin
    case generated
    case manual
}

struct SavedRoute: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var distanceMeters: Double
    var elevationGainMeters: Int
    var points: [RunRoutePoint]
    var source: RouteSource
    var tags: [String]
    var notes: String
    var isFavorite: Bool
    var createdAt: Date
    var updatedAt: Date

    var distanceKm: Double { distanceMeters / 1_000 }
    var hasRoutePoints: Bool { !points.isEmpty }

    static func from(run: RecordedRun, name: String, tags: [String] = [], notes: String = "") -> SavedRoute {
        let source: RouteSource = run.source == .garmin ? .garmin : .recorded
        let gain = RunRoutePoint.ascentMeters(in: run.routePoints)
        let now = Date()
        return SavedRoute(
            id: UUID(),
            name: name,
            distanceMeters: run.distanceMeters,
            elevationGainMeters: Int(gain.rounded()),
            points: run.routePoints,
            source: source,
            tags: tags,
            notes: notes,
            isFavorite: false,
            createdAt: now,
            updatedAt: now
        )
    }
}

struct BenchmarkRoute: Identifiable, Codable, Hashable {
    var id: UUID
    var savedRouteID: UUID
    var enabledAt: Date
    var historicalRunCount: Int
    var personalBestSeconds: TimeInterval?
    var personalBestDate: Date?
    var averagePaceSecondsPerKm: Double?
    var averageDurationSeconds: TimeInterval?
}

enum RouteMatchConfidence: String, Codable, Hashable {
    case matched
    /// Same start and finish and most of the route covered, but the distance differs by more
    /// than a full match allows (an extra detour or a skipped stretch). Compared by pace only.
    case routeVariant
    case possibleMatch
    case noMatch

    /// The run counts toward its route's benchmark history.
    nonisolated var countsTowardRoute: Bool {
        self == .matched || self == .routeVariant
    }

    nonisolated var rank: Int {
        switch self {
        case .matched: 3
        case .routeVariant: 2
        case .possibleMatch: 1
        case .noMatch: 0
        }
    }
}

struct RouteMatchResult: Codable, Hashable {
    var routeID: UUID?
    var candidateRouteID: UUID?
    var confidence: RouteMatchConfidence
    var distanceDeltaMeters: Double
    var startDeltaMeters: Double
    var endDeltaMeters: Double
    var shapeSimilarity: Double
    var isReversed: Bool
    /// Share of the route's length that the run passed within `RouteMatchingService.coverageToleranceMeters` of.
    var routeCoverage: Double? = nil
}

enum BenchmarkRouteTrend: String, Codable, Hashable {
    case improving
    case steady
    case slowing
    case notEnoughData
}

struct BenchmarkRunPerformance: Identifiable, Codable, Hashable {
    var id: UUID { runID }
    var runID: UUID
    var source: RunSmartDataSource
    var startedAt: Date
    var durationSeconds: TimeInterval
    var paceSecondsPerKm: Double
    var averageHeartRateBPM: Int?
    var distanceMeters: Double? = nil
    var matchConfidence: RouteMatchConfidence? = nil

    var isRouteVariant: Bool { matchConfidence == .routeVariant }
}

struct BenchmarkPerformanceAverage: Codable, Hashable {
    var routeID: UUID
    var runCount: Int
    var averageDurationSeconds: TimeInterval
    var averagePaceSecondsPerKm: Double
    var bestPaceSecondsPerKm: Double
    var averageHeartRateBPM: Int?
}

struct MonthlyBenchmarkAverage: Codable, Hashable {
    var routeID: UUID
    var monthStart: Date
    var runCount: Int
    var averageDurationSeconds: TimeInterval
    var averagePaceSecondsPerKm: Double
    var bestPaceSecondsPerKm: Double
    var averageHeartRateBPM: Int?
    var hasEnoughData: Bool
}

struct BenchmarkRouteComparison: Codable, Hashable {
    var routeID: UUID
    var routeName: String
    var matchConfidence: RouteMatchConfidence
    var currentPerformance: BenchmarkRunPerformance
    var previousPerformance: BenchmarkRunPerformance?
    var personalBest: BenchmarkRunPerformance
    var allTimeAverage: BenchmarkPerformanceAverage
    var monthlyAverage: MonthlyBenchmarkAverage
    var recentTrend: BenchmarkRouteTrend
    var routeDistanceMeters: Double? = nil

    var hasEnoughHistory: Bool {
        allTimeAverage.runCount >= 2
    }

    /// A route variant is not the same distance, so total time says nothing about fitness.
    /// Compare pace when either side of the comparison is one.
    var comparesPace: Bool {
        currentPerformance.isRouteVariant || previousPerformance?.isRouteVariant == true
    }

    /// How much longer (positive) or shorter (negative) the current run was than the route.
    var currentDistanceDeltaMeters: Double? {
        guard let run = currentPerformance.distanceMeters, let route = routeDistanceMeters else { return nil }
        return run - route
    }
}

struct OnboardingProfile: Codable, Equatable {
    var displayName: String
    var goal: String
    var experience: String
    var age: Int?
    var averageWeeklyDistanceKm: Double?
    var trainingDataSource: TrainingDataSource?
    var trainingDataUpdatedAt: Date?
    var weeklyRunDays: Int
    var preferredDays: [String]
    var units: String
    var coachingTone: String
    var notificationsEnabled: Bool
    var planAdjustmentConfirmationsEnabled: Bool

    static let empty = OnboardingProfile(
        displayName: "",
        // No hidden default: "10K improvement" was not one of the visible goal
        // options, so a user who never picked a goal had a plan silently built
        // around it (audit §4 Risk 9 / §10 B15). Empty forces an explicit,
        // visible selection before onboarding can advance.
        goal: "",
        experience: "Building base",
        age: nil,
        averageWeeklyDistanceKm: nil,
        trainingDataSource: nil,
        trainingDataUpdatedAt: nil,
        weeklyRunDays: 4,
        preferredDays: ["Tue", "Thu", "Sat", "Sun"],
        units: "Metric",
        coachingTone: "Motivating",
        notificationsEnabled: true,
        planAdjustmentConfirmationsEnabled: true
    )
}

enum TrainingDataSource: String, Codable, Hashable {
    case manual
    case garmin
    case runSmart

    var displayName: String {
        switch self {
        case .manual: "Manual"
        case .garmin: "Garmin"
        case .runSmart: "CoachRunner runs"
        }
    }
}

enum TrainingDataBaseline {
    /// Training runs only: a short test run saved in the app is listed, not averaged.
    static func averageWeeklyDistanceKm(
        from runs: [RecordedRun],
        now: Date = Date(),
        windowWeeks: Int = 4,
        calendar: Calendar = .current
    ) -> Double? {
        let weeks = max(1, windowWeeks)
        guard let start = calendar.date(byAdding: .day, value: -(weeks * 7), to: now) else { return nil }
        let distanceKm = runs.trainingRuns
            .filter { $0.startedAt >= start && $0.startedAt <= now && $0.distanceMeters > 0 }
            .reduce(0.0) { $0 + ($1.distanceMeters / 1_000) }
        guard distanceKm > 0 else { return nil }
        return (distanceKm / Double(weeks) * 10).rounded() / 10
    }

    static func planAverageWeeklyKm(saved: Double?, runs: [RecordedRun], now: Date = Date()) -> Double? {
        if let saved, saved > 0 { return saved }
        return averageWeeklyDistanceKm(from: runs, now: now)
    }

    static func inferredSource(from runs: [RecordedRun]) -> TrainingDataSource? {
        if runs.contains(where: { $0.source == .garmin }) { return .garmin }
        if runs.contains(where: { $0.source == .runSmart || $0.source == .healthKit }) { return .runSmart }
        return nil
    }
}

enum DeviceConnectionState: String, Codable {
    case disconnected
    case connecting
    case connected
    case error
}

struct ConnectedDeviceStatus: Identifiable, Codable, Hashable {
    var id: String { provider }
    var provider: String
    var state: DeviceConnectionState
    var lastSuccessfulSync: Date?
    var permissions: [String]
    var message: String?
    /// Garmin only reports device identity on activity records, never on daily/wellness
    /// summaries - this is the most recently seen device name, cached on garmin_connections.
    var deviceName: String? = nil
}

enum FirstSyncReviewProvider: String, Codable, Hashable {
    case garmin
    case healthKit

    var displayName: String {
        switch self {
        case .garmin: "Garmin"
        case .healthKit: "HealthKit"
        }
    }

    var serviceName: String {
        switch self {
        case .garmin: "Garmin Connect"
        case .healthKit: "HealthKit"
        }
    }

    init?(serviceName: String) {
        if serviceName == "Garmin Connect" || serviceName == "Garmin" {
            self = .garmin
        } else if serviceName == "HealthKit" {
            self = .healthKit
        } else {
            return nil
        }
    }
}

enum FirstSyncNextAction: String, Codable, Hashable {
    case today
    case report
    case plan

    var title: String {
        switch self {
        case .today: "Open Today"
        case .report: "Review Reports"
        case .plan: "Review Plan"
        }
    }
}

struct FirstSyncActivitySummary: Identifiable, Codable, Hashable {
    var id: String
    var title: String
    var dateLabel: String
    var distanceLabel: String
    var hasRoute: Bool

    nonisolated static func from(_ run: RecordedRun) -> FirstSyncActivitySummary {
        FirstSyncActivitySummary(
            id: run.providerActivityID ?? run.id.uuidString,
            title: "\(run.source.displayName) run",
            dateLabel: run.startedAt.formatted(date: .abbreviated, time: .shortened),
            distanceLabel: String(format: "%.1f km", run.distanceMeters / 1_000),
            hasRoute: !run.routePoints.isEmpty
        )
    }
}

struct FirstSyncReview: Identifiable, Codable, Hashable {
    var id: String { provider.rawValue }
    var provider: FirstSyncReviewProvider
    var importedCount: Int
    var skippedDuplicateCount: Int
    var routeAvailabilityCount: Int
    var routeLessCount: Int
    var recentImportedActivities: [FirstSyncActivitySummary]
    var coachCanUse: [String]
    var nextAction: FirstSyncNextAction
    var seen: Bool
    var createdAt: Date

    var summary: String {
        if importedCount == 0, skippedDuplicateCount == 0 {
            return "No new running activities were available from \(provider.displayName) yet."
        }
        if importedCount == 0, skippedDuplicateCount > 0 {
            return "CoachRunner found \(skippedDuplicateCount) already saved or hidden \(activityWord(skippedDuplicateCount)) and did not create duplicates."
        }
        let skipped = skippedDuplicateCount > 0 ? " and skipped \(skippedDuplicateCount) duplicate or hidden \(activityWord(skippedDuplicateCount))" : ""
        return "Imported \(importedCount) \(activityWord(importedCount))\(skipped)."
    }

    var routeSummary: String {
        if importedCount == 0 {
            return "No route data changed in this sync."
        }
        if routeAvailabilityCount == 0 {
            return "\(provider.displayName) did not provide GPS routes for these imports, so route maps and saved-route matching stay limited."
        }
        if routeLessCount == 0 {
            return "Routes are available for all imported activities."
        }
        return "Routes are available for \(routeAvailabilityCount) imported \(activityWord(routeAvailabilityCount)); \(routeLessCount) imported \(activityWord(routeLessCount)) came without route data."
    }

    static func make(
        provider: FirstSyncReviewProvider,
        importedRuns: [RecordedRun],
        skippedDuplicateCount: Int,
        seen: Bool = false,
        createdAt: Date = Date()
    ) -> FirstSyncReview {
        let routeCount = importedRuns.filter { !$0.routePoints.isEmpty }.count
        let routeLess = max(0, importedRuns.count - routeCount)
        let next: FirstSyncNextAction
        if importedRuns.isEmpty {
            next = .today
        } else if importedRuns.contains(where: { !$0.routePoints.isEmpty }) {
            next = .report
        } else {
            next = .plan
        }
        return FirstSyncReview(
            provider: provider,
            importedCount: importedRuns.count,
            skippedDuplicateCount: skippedDuplicateCount,
            routeAvailabilityCount: routeCount,
            routeLessCount: routeLess,
            recentImportedActivities: importedRuns
                .sorted { $0.startedAt > $1.startedAt }
                .prefix(3)
                .map(FirstSyncActivitySummary.from),
            coachCanUse: coachUseItems(provider: provider, importedRuns: importedRuns),
            nextAction: next,
            seen: seen,
            createdAt: createdAt
        )
    }

    private static func coachUseItems(provider: FirstSyncReviewProvider, importedRuns: [RecordedRun]) -> [String] {
        var items: [String] = []
        if importedRuns.isEmpty {
            items.append("Connection status and future sync checks")
            if provider == .healthKit {
                items.append("Health wellness signals when permission allows")
            }
            return items
        }
        items.append("Recent distance, pace, and training history")
        if importedRuns.contains(where: { $0.averageHeartRateBPM != nil }) {
            items.append("Heart-rate context from imported workouts")
        }
        if importedRuns.contains(where: { !$0.routePoints.isEmpty }) {
            items.append("Route-aware run review when GPS route data exists")
        }
        if provider == .healthKit {
            items.append("Health wellness signals when permission allows")
        }
        return items
    }

    private func activityWord(_ count: Int) -> String {
        count == 1 ? "activity" : "activities"
    }
}

enum RunRecordingPhase: String {
    case idle
    case requestingPermission
    case acquiringLocation
    case ready
    case recording
    case paused
    case denied
    case failed
}

struct GoalSummary: Identifiable, Hashable {
    var id: String
    var title: String
    var detail: String
    var progress: Double
    var target: String
    var daysRemaining: Int?
    var trendLabel: String
}

struct ChallengeSummary: Identifiable, Hashable {
    var id: String
    var title: String
    var detail: String
    var progress: Double
    var dayLabel: String
    var isActive: Bool
}

enum HRVSource: String, Codable, Hashable {
    case garmin
    case appleHealth
    case unknown

    var attributionLabel: String? {
        switch self {
        case .garmin:
            return "Garmin"
        case .appleHealth:
            return "Apple Health"
        case .unknown:
            return nil
        }
    }
}

struct HRVReading: Hashable {
    var value: Double
    var source: HRVSource
}

enum HRVResolver {
    static func resolve(garminDirect: HRVReading?, healthKit: HRVReading?) -> HRVReading? {
        if let garminDirect {
            return HRVReading(value: garminDirect.value, source: .garmin)
        }
        guard let healthKit else { return nil }
        switch healthKit.source {
        case .garmin, .appleHealth:
            return healthKit
        case .unknown:
            return healthKit
        }
    }
}

struct RecoverySnapshot: Hashable {
    var readiness: Int
    var bodyBattery: Int
    var sleep: String
    var hrv: String
    var hrvSource: HRVSource = .unknown
    var stress: String
    var recommendation: String
    var includesGarminDeviceSourcedData: Bool = false
}

struct WellnessSnapshot: Hashable {
    var calories: String
    var hydration: String
    var soreness: String
    var mood: String
    var checkInStatus: String
}

/// Today's activity metrics read from Apple HealthKit (steps, active calories, sleep).
/// These are HealthKit-sourced, so the UI attributes them to "Apple Health" (see HRV policy).
struct HealthDailySummary: Hashable {
    var steps: Int?
    var activeCalories: Int?
    var sleepSeconds: TimeInterval?

    static let empty = HealthDailySummary(steps: nil, activeCalories: nil, sleepSeconds: nil)

    var hasAnyData: Bool { steps != nil || activeCalories != nil || sleepSeconds != nil }

    var stepsDisplay: String {
        guard let steps else { return "--" }
        return steps >= 1000 ? String(format: "%.1fk", Double(steps) / 1000) : "\(steps)"
    }

    var caloriesDisplay: String { activeCalories.map { "\($0)" } ?? "--" }

    var sleepDisplay: String {
        guard let sleepSeconds, sleepSeconds > 0 else { return "--" }
        let totalMinutes = Int(sleepSeconds / 60)
        return "\(totalMinutes / 60)h \(totalMinutes % 60)m"
    }
}

struct DailyWellnessPoint: Hashable {
    var date: Date
    var hrvMilliseconds: Double?
    var hrvSource: HRVSource = .unknown
    var trainingReadiness: Int?
    var bodyBattery: Int?
}

struct WellnessTrendSeries: Hashable {
    var days: [DailyWellnessPoint]
    var hrvBars: [CGFloat]
    var readinessBars: [CGFloat]
    var hrvTrendSummary: String
    var readinessTrendSummary: String
    var latestHRVDisplay: String
    var latestHRVSource: HRVSource = .unknown
    var latestReadinessDisplay: String

    /// The panel itself explains *why* a window is empty and how far along it is
    /// (see WellnessTrendPanel.progressNote), so these summaries stay neutral rather
    /// than repeating "Need more synced days" directly above that note.
    static let empty = WellnessTrendSeries(
        days: [],
        hrvBars: [],
        readinessBars: [],
        hrvTrendSummary: "No synced days yet",
        readinessTrendSummary: "No synced days yet",
        latestHRVDisplay: "--",
        latestHRVSource: .unknown,
        latestReadinessDisplay: "--"
    )
}

struct ShoeSummary: Identifiable, Hashable {
    var id: String
    var name: String
    var distanceKm: Double
    var limitKm: Double
    var status: String
}

struct ReminderPreference: Identifiable, Hashable {
    var id: String
    var title: String
    var detail: String
    var enabled: Bool
}

struct RunReportSummary: Identifiable, Codable, Hashable {
    var id: String
    var title: String
    var dateLabel: String
    var distance: String
    var pace: String
    var score: Int
    var insight: String
    var source: String = ""
    var runID: String? = nil
    var duration: String = "—"
    var averageHeartRate: String = "—"
    var isGenerated: Bool? = true

    var hasGeneratedReport: Bool {
        isGenerated ?? true
    }

    var displayTitle: String { RunSmartAttribution.displayReportTitle(title) }
    var displaySource: String { RunSmartAttribution.displaySourceLabel(source) }
}

struct CoachRunNotes: Codable, Hashable {
    var summary: String
    var effort: String
    var recovery: String
    var nextSessionNudge: String
    var keyInsights: [String]? = nil
    var pacing: String? = nil
    var biomechanics: String? = nil
    var recoveryTimeline: [String]? = nil
}

struct StructuredNextWorkout: Codable, Hashable {
    var title: String
    var dateLabel: String?
    var distance: String?
    var target: String?
    var notes: String?
    /// `yyyy-MM-dd`. `dateLabel` is only text for the reader. Nil in reports saved before 1.3.3.
    var scheduledDate: String? = nil
    /// Set when this suggestion is a run the plan already has.
    var plannedWorkoutID: UUID? = nil
}

struct RunReportDetail: Identifiable, Codable, Hashable {
    var id: String
    var runID: String
    var title: String
    var dateLabel: String
    var source: String
    var distance: String
    var duration: String
    var averagePace: String
    var averageHeartRate: String
    var coachScore: Int?
    var notes: CoachRunNotes
    var structuredNextWorkout: StructuredNextWorkout?
    var isGenerated: Bool? = true
    /// AI-written "what went well" line for share images. Nil for fallback text and older reports.
    var shareHighlight: String? = nil

    var hasGeneratedReport: Bool {
        isGenerated ?? true
    }

    var displayTitle: String { RunSmartAttribution.displayReportTitle(title) }
    var displaySource: String { RunSmartAttribution.displaySourceLabel(source) }

    var summary: RunReportSummary {
        RunReportSummary(
            id: id,
            title: title,
            dateLabel: dateLabel,
            distance: distance,
            pace: averagePace,
            score: coachScore ?? 0,
            insight: notes.summary,
            source: source,
            runID: runID,
            duration: duration,
            averageHeartRate: averageHeartRate,
            isGenerated: isGenerated
        )
    }

    func withGarminDeviceFallback(for run: RecordedRun, fallbackGarminDeviceName: String?) -> RunReportDetail {
        guard run.source == .garmin else { return self }
        var copy = self
        let sourceLabel = RunSmartAttribution.sourceLabel(for: run, fallbackGarminDeviceName: fallbackGarminDeviceName)
        copy.source = sourceLabel
        copy.title = "\(sourceLabel) Run Report"
        return copy
    }
}

struct PostRunDebriefModel: Hashable {
    enum Source: String, Hashable {
        case ai
        case onDevice = "on_device"
        case fallback
    }

    var headline: String
    var debrief: String
    var tomorrow: String
    var planImpact: String?
    var source: Source

    static func fallback(for run: RecordedRun?) -> PostRunDebriefModel {
        let distanceKm = (run?.distanceMeters ?? 0) / 1_000
        let durationMin = Int((run?.movingTimeSeconds ?? 0) / 60)
        let distanceStr = distanceKm > 0 ? String(format: "%.1f km", distanceKm) : "this effort"
        let durationStr = durationMin > 0 ? " in \(durationMin) min" : ""
        return PostRunDebriefModel(
            headline: "Run logged",
            debrief: "You covered \(distanceStr)\(durationStr). CoachRunner has recorded this effort.",
            tomorrow: "Check Today tomorrow for your next recommended session.",
            planImpact: nil,
            source: .fallback
        )
    }
}

struct WeeklyProgressSummary: Hashable, Codable {
    enum Source: String, Hashable, Codable {
        case ai
        case fallback
    }

    var headline: String
    var narrative: String
    var forwardLook: String
    var weekLabel: String
    var generatedDate: Date
    var isoWeekKey: String         // e.g. "2026-W21" -- cache key
    var source: Source

    static func fallback(runsCompleted: Int, totalDistanceKm: Double) -> WeeklyProgressSummary {
        let distanceStr = String(format: "%.1f km", totalDistanceKm)
        let runWord = runsCompleted == 1 ? "run" : "runs"
        return WeeklyProgressSummary(
            headline: "\(runsCompleted) \(runWord) · \(distanceStr)",
            narrative: "This is everything you have logged since Monday.",
            forwardLook: "Check Today for your next recommended session.",
            weekLabel: "This week",
            generatedDate: Date(),
            isoWeekKey: WeeklyProgressSummary.currentISOWeekKey(),
            source: .fallback
        )
    }

    static func currentISOWeekKey() -> String {
        // ISO 8601 calendar guarantees deterministic week boundaries regardless of device locale.
        // Using .component(_:from:) returns Int directly — no optional unwrapping needed.
        var iso = Calendar(identifier: .iso8601)
        iso.locale = Locale(identifier: "en_US_POSIX")
        let year = iso.component(.yearForWeekOfYear, from: Date())
        let week = iso.component(.weekOfYear, from: Date())
        return String(format: "%04d-W%02d", year, week)
    }

    static func isNewWeek(since lastKey: String) -> Bool {
        currentISOWeekKey() != lastKey
    }
}

/// What a saved weekly card was built from. A different value means the card is out of date.
struct WeeklySummarySignature: Codable, Hashable {
    let isoWeekKey: String
    let runCount: Int
    /// Total distance to 0.1 km, as shown on the card.
    let distanceTenthsKm: Int

    init(isoWeekKey: String, runs: [RecordedRun]) {
        self.isoWeekKey = isoWeekKey
        runCount = runs.count
        distanceTenthsKm = Int((runs.reduce(0) { $0 + $1.distanceMeters } / 100).rounded())
    }
}

struct PostActivityOutcome: Hashable {
    var canonicalRun: RecordedRun
    var report: RunReportDetail?
    var completedWorkout: WorkoutSummary?
    var didCompletePlannedWorkout: Bool
    var debrief: PostRunDebriefModel?          // E6: AI post-run debrief
}

struct TrainingLoadSnapshot: Hashable {
    var loadLabel: String
    var loadValue: Int
    var acwr: String
    var consistency: Int
    var paceTrend: String
    var weeklyRecap: String
}

struct ShareableAchievement: Identifiable, Hashable {
    var id: String
    var title: String
    var subtitle: String
    var symbol: String
    var tintName: String
}

extension GoalSummary {
    static let loading = GoalSummary(id: "", title: "—", detail: "", progress: 0, target: "—", daysRemaining: nil, trendLabel: "—")
}

extension ChallengeSummary {
    static let loading = ChallengeSummary(id: "", title: "—", detail: "", progress: 0, dayLabel: "—", isActive: false)
}

extension RecoverySnapshot {
    static let loading = RecoverySnapshot(readiness: 0, bodyBattery: 0, sleep: "—", hrv: "—", stress: "—", recommendation: "Loading recovery data…")
}

extension WellnessSnapshot {
    static let empty = WellnessSnapshot(calories: "—", hydration: "—", soreness: "—", mood: "—", checkInStatus: "No wellness check-in yet.")
}

extension TrainingLoadSnapshot {
    static let loading = TrainingLoadSnapshot(loadLabel: "—", loadValue: 0, acwr: "—", consistency: 0, paceTrend: "—", weeklyRecap: "Loading training data…")
}
