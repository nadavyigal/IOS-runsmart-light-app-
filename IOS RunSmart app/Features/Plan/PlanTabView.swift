import SwiftUI

struct PlanTabView: View {
    @Environment(\.runSmartServices) private var services
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var session: SupabaseSession
    @EnvironmentObject private var planGeneration: PlanGenerationStore
    @EnvironmentObject private var athleteFeedback: AthleteFeedbackStore
    /// Story 3.3: the coach header renders only while this gate is active.
    @EnvironmentObject private var coachPresence: CoachPresence

    @State private var weekWorkouts: [WorkoutSummary] = []
    @State private var nextWorkouts: [WorkoutSummary] = []
    @State private var workoutsByDate: [String: WorkoutSummary] = [:]
    @State private var displayedMonth: Date = Date()
    @State private var isLoadingMonthWorkouts: Bool = true
    @State private var recentRuns: [RecordedRun] = []
    /// Real consistency and base values for the Progress cards (Stage 4); computed once per load.
    @State private var progressSummary: ProfileOptimizationSummary = .loading
    @State private var activePlan: TrainingPlanSnapshot?
    @State private var planConfirmedMissing = false
    @State private var todayRecommendation: TodayRecommendation = .placeholder
    @State private var goal: GoalSummary = .loading
    @State private var challenge: ChallengeSummary = .loading
    @State private var recovery: RecoverySnapshot = .loading
    @State private var trainingLoad: TrainingLoadSnapshot = .loading
    @State private var viewMode: PlanViewMode = .month
    /// A week note's week to scroll to once its month's cards exist (Story 3.2).
    @State private var pendingFocusDate: Date?
    @State private var navPath: [SecondaryDestination] = []

    private var weekRangeLabel: String {
        let calendar = Calendar.current
        let today = Date()
        guard let start = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: today)),
              let end = calendar.date(byAdding: .day, value: 6, to: start) else { return "" }
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return "\(formatter.string(from: start)) - \(formatter.string(from: end))"
    }

    private func monthBounds(for month: Date) -> (start: Date, end: Date) {
        PlanPresentationModels.monthQueryBounds(for: month)
    }

    private var planWeeks: [PlanWeekSummary] {
        let monthWorkouts = Array(workoutsByDate.values)
        let workouts = PlanPresentationModels.uniqueWorkouts([monthWorkouts, weekWorkouts, nextWorkouts])
        return PlanPresentationModels.makeWeeks(displayedMonth: displayedMonth, workouts: workouts)
    }

    private var currentWeek: PlanWeekSummary? {
        planWeeks.first(where: \.isCurrentWeek) ?? planWeeks.first
    }

    private var reviewWeeks: [PlanWeekSummary] {
        let currentID = currentWeek?.id
        return planWeeks.filter { $0.id != currentID }
    }

    var body: some View {
        let explanation = planExplanation
        let current = currentWeek
        let weeksForReview = reviewWeeks.isEmpty ? planWeeks : reviewWeeks

        NavigationStack(path: $navPath) {
            ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: RunSmartSpacing.cardGap) {
                    header

                    // Never leave Plan as an empty calendar while the coach
                    // builds the plan, and keep the retry here (WP-43 S1).
                    if let card = PlanGenerationCard.resolve(
                        generation: planGeneration.state,
                        planConfirmedMissing: planConfirmedMissing,
                        hasCompletedOnboarding: session.hasCompletedOnboarding
                    ) {
                        PlanGenerationStatusCard(card: card, coachName: coachPresence.coachName, onRetry: retryPlanGeneration)
                    }

                    if let current {
                        PlanCurrentWeekSection(week: current, coachName: coachPresence.coach?.coachName) { workout in
                            Analytics.trackPlanWorkoutTapped(
                                workoutType: workout.kind.rawValue,
                                weekNumber: current.weekNumber
                            )
                            openWorkoutDetail(workout)
                        }
                        // Scroll target for a current-week coach note opened from Today. When
                        // Weekly Review falls back to every week, its card for this week is the
                        // target instead, so the id is never used twice.
                        .id(reviewWeeks.isEmpty ? AnyHashable("plan-this-week") : AnyHashable(current.id))
                        .runSmartStaggeredAppear(index: 0)

                        FlexWeekAdjustPill {
                            router.openFlexWeek(entryPoint: .planPill)
                        }
                        .runSmartStaggeredAppear(index: 1)
                    }

                    Button(action: openPlanCoach) {
                        HStack(spacing: 10) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Color.accentPrimary)
                            Text("Explain this week")
                                .font(.bodyMD.weight(.semibold))
                                .foregroundStyle(Color.accentPrimary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.accentPrimary)
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 44)
                        .background(Color.accentPrimary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.accentPrimary.opacity(0.2), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .runSmartStaggeredAppear(index: 2)

                    if explanation.trigger != .normal || !explanation.isOnTrack {
                        PlanExplanationCard(
                            title: explanation.isOnTrack ? "Plan is on track" : "Plan adjusted because...",
                            explanation: explanation,
                            onAction: { handleExplanationAction(explanation) }
                        )
                        .runSmartStaggeredAppear(index: 3)
                    }

                    SegmentedPillPicker(values: PlanViewMode.allCases, selection: $viewMode) { $0.rawValue }
                        .runSmartStaggeredAppear(index: 4)

                    switch viewMode {
                    case .month:
                        MonthlyScheduleCard(
                            displayedMonth: displayedMonth,
                            workoutsByDate: workoutsByDate,
                            onSelectWorkout: openWorkoutDetail,
                            onPreviousMonth: showPreviousMonth,
                            onNextMonth: showNextMonth
                        )
                    case .weekly:
                        PlanWeeklyReviewSection(weeks: weeksForReview, coveredWeeks: planWeeks,
                                                month: displayedMonth, coachName: coachPresence.coach?.coachName,
                                                onWorkout: openWorkoutDetail)
                    case .progress:
                        PlanProgressSection(
                            goal: goal,
                            challenge: challenge,
                            trainingLoad: trainingLoad,
                            runs: recentRuns,
                            summary: progressSummary
                        )
                    }

                    PlanCoachNotesCard(workouts: nextWorkouts, goal: goal) { workout in
                        openWorkoutDetail(workout)
                    } onAll: {
                        showWeeklyReview()
                    }
                    .runSmartStaggeredAppear(index: 5)

                    PlanActionGrid(
                        onAdd: openAddActivity,
                        onCoach: openPlanCoach
                    )

                    if viewMode == .progress {
                        ChallengePlanCard(challenge: challenge) {
                            open(.challenges)
                        }

                        RecoveryInsightPlanCard(recovery: recovery, trainingLoad: trainingLoad)

                        RunTrendChartCard(runs: recentRuns)
                    }
                }
                .foregroundStyle(Color.textPrimary)
                .padding(.horizontal, RunSmartSpacing.md)
                .padding(.top, 18)
                .padding(.bottom, 140)
            }
            .onChange(of: planWeeks.map(\.id)) { _, _ in scrollToFocusedWeek(proxy) }
            .onChange(of: pendingFocusDate) { _, _ in scrollToFocusedWeek(proxy) }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: SecondaryDestination.self) { destination in
                SecondaryFlowView(destination: destination)
            }
        }
        .onAppear {
            Analytics.trackPlanViewed(
                weekNumber: currentWeek?.weekNumber,
                hasActivePlan: activePlan != nil
            )
        }
        .task {
            await loadPlanData()
        }
        .task(id: displayedMonth) {
            await loadMonthData()
        }
        .onAppear(perform: openFocusedWeek)
        .onChange(of: router.planFocusDate) { _, _ in openFocusedWeek() }
        .onReceive(NotificationCenter.default.publisher(for: .runSmartPlanDidChange)) { _ in
            refreshPlanAndMonth()
        }
        .onReceive(NotificationCenter.default.publisher(for: .runSmartRunsDidChange)) { _ in
            refreshPlanAndMonth()
        }
    }

    private func loadPlanData() async {
        async let weekTask = services.weeklyPlan()
        async let nextTask = services.nextWorkouts(limit: 3)
        async let runsTask = services.recentRuns().trainingRuns
        async let planTask = services.activeTrainingPlan()
        async let todayTask = services.todayRecommendation()
        async let goalTask = services.activeGoal()
        async let challengeTask = services.activeChallenge()
        async let recoveryTask = services.recoverySnapshot()
        async let loadTask = services.trainingLoadSnapshot()
        async let historyTask = TrainingAnalyticsHistory.load(from: services)
        let (ww, nw, runs, plan, today, g, ch, rec, load, history) = await (
            weekTask,
            nextTask,
            runsTask,
            planTask,
            todayTask,
            goalTask,
            challengeTask,
            recoveryTask,
            loadTask,
            historyTask
        )
        let missing = plan == nil ? await services.isActivePlanConfirmedMissing() : false
        weekWorkouts = ww
        nextWorkouts = nw
        recentRuns = runs
        // 120-day history: the 4- and 8-week tiles need more than the 14-day list.
        progressSummary = history.optimizationSummary(goal: "")
        activePlan = plan
        planConfirmedMissing = missing
        todayRecommendation = today
        goal = g
        challenge = ch
        recovery = rec
        trainingLoad = load
    }

    private func loadMonthData() async {
        isLoadingMonthWorkouts = true
        let (startDate, endDate) = monthBounds(for: displayedMonth)
        let loaded = await services.planWorkouts(from: startDate, to: endDate)
        workoutsByDate = Dictionary(
            loaded.map { w in (ISO8601DateFormatter.shortDate.string(from: w.scheduledDate), w) },
            uniquingKeysWith: { first, _ in first }
        )
        isLoadingMonthWorkouts = false
    }

    private func refreshPlanAndMonth() {
        Task {
            await loadPlanData()
            await loadMonthData()
        }
    }

    private func open(_ destination: SecondaryDestination) {
        navPath.append(destination)
    }

    private func openWorkoutDetail(_ workout: WorkoutSummary) {
        open(.workoutDetail(workout))
    }

    private func openAddActivity() {
        router.open(.addActivity)
    }

    private func openPlanCoach() {
        router.openCoach(context: .plan)
    }

    /// Rebuilds the plan from the saved profile without leaving Plan
    /// (WP-43 S1). Uses the same request the onboarding completion builds.
    private func retryPlanGeneration() {
        planGeneration.markGenerating()
        Task {
            let request = TrainingGoalRequest.onboardingDefault(from: session.onboardingProfile)
            _ = await services.saveTrainingGoal(request)
        }
    }

    private func showPreviousMonth() {
        displayedMonth = Calendar.current.date(byAdding: .month, value: -1, to: displayedMonth) ?? displayedMonth
    }

    private func showNextMonth() {
        displayedMonth = Calendar.current.date(byAdding: .month, value: 1, to: displayedMonth) ?? displayedMonth
    }

    private func showWeeklyReview() {
        viewMode = .weekly
    }

    /// Opens the weekly view on the month of a week note picked in My coach.
    private func openFocusedWeek() {
        guard let date = router.planFocusDate else { return }
        router.planFocusDate = nil
        displayedMonth = date
        viewMode = .weekly
        pendingFocusDate = date
    }

    /// Scrolls to the card for the focused week once it exists, so its note comes on screen
    /// (and is marked read by the card). Waits if the month's weeks haven't loaded yet.
    private func scrollToFocusedWeek(_ proxy: ScrollViewProxy) {
        guard let date = pendingFocusDate else { return }
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)
        if let week = planWeeks.first(where: {
            day >= calendar.startOfDay(for: $0.startDate) && day <= calendar.startOfDay(for: $0.endDate)
        }) {
            pendingFocusDate = nil
            withAnimation { proxy.scrollTo(week.id, anchor: .top) }
            return
        }
        // No card covers that week (its workouts were removed): scroll to its standalone note.
        let anchor = PlanWeekNoteAnchor.id(for: date, calendar: calendar)
        if athleteFeedback.notes.contains(where: { PlanWeekNoteAnchor.id(for: $0) == anchor }) {
            pendingFocusDate = nil
            withAnimation { proxy.scrollTo(anchor, anchor: .top) }
        }
    }

    /// A6 while linked; the solo "Plan" title otherwise (A14).
    @ViewBuilder
    private var header: some View {
        if let coachHeader = PlanCoachHeader.make(
            coach: coachPresence.coach,
            planMode: coachPresence.planMode,
            goal: activePlan?.title
        ) {
            PlanCoachHeaderView(header: coachHeader, soloTitle: Self.soloTitle) {
                router.open(.myCoach)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                BoardScreenTitle(title: Self.soloTitle, font: .displayLG)
                if let meta = soloMetaLine {
                    Text(verbatim: meta)
                        .font(.bodySM)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        }
    }

    /// Board meta line: "Half marathon · Week 4 of 12". Unknown parts are left out.
    private var soloMetaLine: String? {
        guard let plan = activePlan else { return nil }
        var parts: [String] = []
        if !plan.title.isEmpty { parts.append(plan.title) }
        if plan.totalWeeks > 0 {
            let week = TrainingMetrics.currentWeekNumber(planStartDate: plan.startDate, totalWeeks: plan.totalWeeks, now: Date())
            parts.append("Week \(week) of \(plan.totalWeeks)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static let soloTitle = "Plan"

    private var plannedTodayWorkout: WorkoutSummary? {
        nextWorkouts.first(where: { $0.isToday }) ?? weekWorkouts.first(where: { Calendar.current.isDateInToday($0.scheduledDate) })
    }

    private var planExplanation: PlanExplanation {
        PlanExplanation.make(
            activePlan: activePlan,
            todayWorkout: plannedTodayWorkout,
            weekWorkouts: weekWorkouts,
            nextWorkouts: nextWorkouts,
            recentRuns: recentRuns,
            recovery: recovery,
            recommendation: todayRecommendation
        )
    }

    private func handleExplanationAction(_ explanation: PlanExplanation) {
        switch explanation.trigger {
        case .missedWorkout:
            if let reason = FlexWeekEntryPresentation.preselectedMissedReason(from: weekWorkouts) {
                router.openFlexWeek(preselectedReason: reason, entryPoint: .missedWorkoutReschedule)
            } else {
                router.openFlexWeek(entryPoint: .planExplanation)
            }
        case .lowRecovery:
            if let workout = plannedTodayWorkout ?? nextWorkouts.first {
                open(.amendWorkout(workout))
            } else {
                router.openFlexWeek(entryPoint: .planExplanation)
            }
        case .extraRun:
            router.openFlexWeek(entryPoint: .planExplanation)
        case .normal where explanation.action == "Set a goal":
            open(.goalWizard)
        default:
            openPlanCoach()
        }
    }
}

private enum PlanViewMode: String, CaseIterable, Hashable, Identifiable {
    case month = "Monthly"
    case weekly = "Weekly"
    case progress = "Progress"
    var id: String { rawValue }
}

private struct PlanCoachNotesCard: View {
    @Environment(\.coachAssistantActive) private var coachAssistantActive
    var workouts: [WorkoutSummary]
    var goal: GoalSummary
    var onWorkout: (WorkoutSummary) -> Void
    var onAll: () -> Void

    var body: some View {
        RunSmartPanel(cornerRadius: 20, padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(CoachAssistantCopy.apply("Upcoming from Your Coach", assistant: coachAssistantActive))
                        .font(.bodyLG.weight(.semibold))
                    Spacer()
                    Button("View all", action: onAll)
                        .font(.bodyMD.weight(.semibold))
                        .foregroundStyle(Color.accentPrimary)
                }

                ForEach(Array(workouts.prefix(2))) { workout in
                    Button { onWorkout(workout) } label: {
                        HStack(spacing: 14) {
                            RunSmartIconMark(size: 58, tint: .accentPrimary)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(workout.weekday.capitalized): \(workout.title)")
                                    .font(.bodyLG.weight(.semibold))
                                    .foregroundStyle(Color.textPrimary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.72)
                                Text(workout.detail.isEmpty ? goal.detail : workout.detail)
                                    .font(.bodyMD)
                                    .foregroundStyle(Color.textSecondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            RunSmartIconMark(size: 28, tint: .textSecondary)
                        }
                        .padding(10)
                        .background(Color.surfaceCard.opacity(0.72), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct PlanCurrentWeekSection: View {
    var week: PlanWeekSummary
    var coachName: String? = nil
    var onWorkout: (WorkoutSummary) -> Void

    var body: some View {
        PlanWeekSummaryCard(week: week, coachName: coachName, onWorkout: onWorkout)
    }
}

/// Scroll ids for standalone week notes (weeks with no plan card), keyed by `week_start`.
enum PlanWeekNoteAnchor {
    static func id(for note: AthleteFeedbackNote) -> String? {
        note.weekStart.map { "week-note-\($0)" }
    }

    static func id(for date: Date, calendar: Calendar) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return "week-note-\(CoachReadDay.iso(date, calendar: gregorian))"
    }
}

private struct PlanWeeklyReviewSection: View {
    var weeks: [PlanWeekSummary]
    /// Every week card on screen (including This Week), so no note shows twice.
    var coveredWeeks: [PlanWeekSummary] = []
    var month: Date = Date()
    var coachName: String? = nil
    var onWorkout: (WorkoutSummary) -> Void
    @EnvironmentObject private var feedback: AthleteFeedbackStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            uncoveredNotes
            HStack {
                Text("Weekly Review")
                    .font(.headingMD)
                Spacer()
                Text("Week by week")
                    .font(.labelSM)
                    .foregroundStyle(Color.textSecondary)
            }

            if weeks.isEmpty {
                RunSmartPanel(cornerRadius: 20, padding: 16) {
                    Text("Create or sync a plan to see weekly workouts here.")
                        .font(.bodyMD)
                        .foregroundStyle(Color.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                // Lazy, so a past week's coach note is marked read only when its card comes on screen.
                LazyVStack(spacing: 14) {
                    ForEach(weeks) { week in
                        PlanWeekSummaryCard(week: week, coachName: coachName, onWorkout: onWorkout)
                            .id(week.id)
                    }
                }
            }
        }
    }
}

extension PlanWeeklyReviewSection {
    /// Week notes whose week has no card here (all its workouts were removed). They stay
    /// readable on their own, under the week they were written for.
    @ViewBuilder
    fileprivate var uncoveredNotes: some View {
        let calendar = Calendar.current
        let notes = feedback.uncoveredWeekNotes(
            month: month, weeks: (coveredWeeks + weeks).map { ($0.startDate, $0.endDate) }, calendar: calendar
        )
        if !notes.isEmpty {
            // Lazy, and each note marks itself read only when it comes on screen.
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(notes) { note in
                    VStack(alignment: .leading, spacing: 6) {
                        if let start = note.weekStartDate(calendar: calendar) {
                            Text("Week of \(AthleteFeedbackFormat.shortDate(start))")
                                .font(.labelSM)
                                .foregroundStyle(Color.textSecondary)
                        }
                        AthleteFeedbackCard(note: note)
                    }
                    .id(PlanWeekNoteAnchor.id(for: note))
                    .task(id: note.id) { await feedback.markRead([note]) }
                }
            }
        }
    }
}

private struct PlanWeekSummaryCard: View {
    var week: PlanWeekSummary
    var coachName: String? = nil
    var onWorkout: (WorkoutSummary) -> Void

    private var weekTitle: String {
        week.isCurrentWeek ? "This week" : "Week \(week.weekNumber)"
    }

    private var doneWorkouts: [WorkoutSummary] {
        week.visibleWorkouts.filter(\.isComplete)
    }

    /// Board line: "2 of 6 done · 11.4 of 36.4 km".
    private var progressLine: String {
        let doneKm = doneWorkouts.reduce(0) { $0 + PlanPresentationModels.plannedDistanceKm(from: $1.distance) }
        let km = String(format: "%.1f of %.1f km", doneKm, week.totalDistanceKm)
        return "\(doneWorkouts.count) of \(week.totalWorkouts) done · \(km)"
    }

    /// One bar per day: done berry, today half berry, the rest soft grey.
    private var dayBars: [Color] {
        let calendar = week.calendar
        let today = Date()
        return (0..<7).map { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: week.startDate) else { return Color.surfaceElevated }
            let dayWorkouts = week.visibleWorkouts.filter { calendar.isDate($0.scheduledDate, inSameDayAs: day) }
            if !dayWorkouts.isEmpty, dayWorkouts.allSatisfy(\.isComplete) { return Color.accentPrimary }
            if calendar.isDate(day, inSameDayAs: today) { return Color.accentPrimary.opacity(0.35) }
            return Color.surfaceElevated
        }
    }

    /// Seven days in order; a day with no workout shows as Rest (board PlanAthlete).
    private var dayRows: [(date: Date, workouts: [WorkoutSummary])] {
        let calendar = week.calendar
        return (0..<7).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: week.startDate) else { return nil }
            let workouts = week.visibleWorkouts.filter { calendar.isDate($0.scheduledDate, inSameDayAs: day) }
            return (day, workouts)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(weekTitle)
                    .font(.system(size: 22, weight: .heavy))
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text(week.dateRangeLabel)
                    .font(.labelLG)
                    .foregroundStyle(Color.textSecondary)
            }

            HStack(spacing: 5) {
                ForEach(Array(dayBars.enumerated()), id: \.offset) { _, color in
                    Capsule().fill(color).frame(height: 5)
                }
            }
            .padding(.top, 14)
            .padding(.bottom, 6)
            .accessibilityHidden(true)

            Text(verbatim: progressLine)
                .font(.labelLG.weight(.regular))
                .foregroundStyle(Color.textSecondary)
                .padding(.bottom, 6)

            // Story 3.2: the coach's week note, pinned at the top of its week.
            AthleteWeekFeedbackSection(start: week.startDate, end: week.endDate, calendar: week.calendar)
                .padding(.vertical, 4)

            VStack(spacing: 0) {
                ForEach(dayRows, id: \.date) { row in
                    if row.workouts.isEmpty {
                        PlanRestDayRow(date: row.date)
                    } else {
                        ForEach(row.workouts) { workout in
                            Button { onWorkout(workout) } label: {
                                PlanWeekWorkoutRow(workout: workout, coachName: coachName)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 10)
        .background {
            RoundedRectangle(cornerRadius: RunSmartRadius.lg, style: .continuous)
                .fill(Color.surfaceCard)
                .overlay {
                    if week.isCurrentWeek {
                        LinearGradient(
                            stops: [
                                .init(color: Color.accentPrimarySoft, location: 0),
                                .init(color: Color.surfaceCard.opacity(0), location: 0.55)
                            ],
                            startPoint: UnitPoint(x: 0.4, y: 0),
                            endPoint: UnitPoint(x: 0.6, y: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: RunSmartRadius.lg, style: .continuous))
                    }
                }
        }
        .overlay(
            RoundedRectangle(cornerRadius: RunSmartRadius.lg, style: .continuous)
                .stroke(week.isCurrentWeek ? Color.accentPrimary.opacity(0.7) : Color.border, lineWidth: week.isCurrentWeek ? 1.5 : 1)
        )
    }
}

private struct PlanWeekWorkoutRow: View {
    var workout: WorkoutSummary
    var coachName: String? = nil

    private var isToday: Bool {
        Calendar.current.isDateInToday(workout.scheduledDate)
    }

    private static func tagName(_ name: String?) -> String {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? CoachLockCopy.fallbackCoachName : trimmed
    }

    var body: some View {
        HStack(spacing: 12) {
            WorkoutTypeTile(kind: workout.kind)

            Text(isToday ? "Today" : shortWeekday)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isToday ? Color.accentPrimary : Color.textTertiary)
                .frame(width: 44, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            VStack(alignment: .leading, spacing: 1) {
                Text("\(workout.title) · \(workout.distance)")
                    .font(.bodyLG.weight(.semibold))
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if workout.coachLocked {
                    // C8.2 AC4, C8.4 G7, C8.15 AC3: "From / Set by / Edited by {Coach}", "Changed by you".
                    CoachLockTag(coachName: Self.tagName(coachName), workout: workout)
                }
            }

            Spacer(minLength: 0)

            statusDot
        }
        .padding(.vertical, 7)
        .padding(.horizontal, isToday ? 8 : 0)
        .background {
            if isToday {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.accentPrimary.opacity(0.07))
            }
        }
        .padding(.horizontal, isToday ? -8 : 0)
        .opacity(workout.isComplete ? 0.6 : 1)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(workout.isComplete ? "Done" : "")
    }

    @ViewBuilder
    private var statusDot: some View {
        if workout.isComplete {
            Circle()
                .fill(Color.accentPrimary)
                .frame(width: 22, height: 22)
                .overlay(
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(Color.onAccent)
                )
        } else if isToday {
            Circle().strokeBorder(Color.accentPrimary, lineWidth: 2).frame(width: 22, height: 22)
        } else {
            Circle().strokeBorder(Color.textPrimary.opacity(0.22), lineWidth: 1.5).frame(width: 22, height: 22)
        }
    }

    private var shortWeekday: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE"
        return formatter.string(from: workout.scheduledDate)
    }
}

private struct PlanRestDayRow: View {
    var date: Date

    private var shortWeekday: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE"
        return formatter.string(from: date)
    }

    var body: some View {
        HStack(spacing: 12) {
            WorkoutTypeTile(kind: nil)
            Text(shortWeekday)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.textTertiary)
                .frame(width: 44, alignment: .leading)
            Text("Rest")
                .font(.bodyLG.weight(.medium))
                .foregroundStyle(Color.textTertiary)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 7)
        .accessibilityElement(children: .combine)
    }
}

/// Small icon and text with a 4 pt gap, for the "From {coach}" by-line.
private struct CompactBylineLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.font(.system(size: 9, weight: .bold))
            configuration.title
        }
    }
}

struct WorkoutDayCard: View {
    var workout: WorkoutSummary

    private var tint: Color {
        switch workout.kind {
        case .tempo, .intervals, .hills: return .accentEnergy
        case .long: return .accentMagenta
        case .strength, .recovery: return .accentRecovery
        default: return .accentSuccess
        }
    }

    var body: some View {
        VStack(spacing: 7) {
            Text(workout.weekday)
                .font(.caption2.bold())
                .foregroundStyle(Color.textSecondary)
                .lineLimit(1)
            Text(workout.date)
                .font(.title3.weight(workout.isToday ? .bold : .semibold))
                .frame(height: 26)
            Image(systemName: workout.kind.symbol)
                .font(.system(size: 24, weight: .black))
                .foregroundStyle(workout.isToday ? Color.onAccent : tint)
                .frame(width: 40, height: 40)
                .background(workout.isToday ? Color.accentPrimary : tint.opacity(0.14), in: Circle())
            Text(workout.title)
                .font(.caption2.weight(.semibold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.72)
                .frame(height: 32, alignment: .top)
            Text(workout.distance)
                .font(.caption2)
                .foregroundStyle(Color.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
            Spacer(minLength: 0)
            Image(systemName: workout.isComplete ? "checkmark.circle.fill" : "list.bullet.rectangle")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(workout.isComplete ? Color.accentPrimary : Color.textTertiary)
                .frame(width: 28, height: 24)
        }
        .frame(width: 86, height: 174)
        .padding(.vertical, 12)
        .padding(.horizontal, 8)
        .background(
            LinearGradient(
                colors: workout.isToday ? [Color.textPrimary.opacity(0.12), Color.accentPrimary.opacity(0.06)] : [Color.textPrimary.opacity(0.055), Color.textPrimary.opacity(0.025)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(workout.isToday ? Color.accentPrimary : Color.borderSubtle, lineWidth: workout.isToday ? 1.5 : 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct PlanWorkoutDayCard: View {
    var workout: WorkoutSummary

    private var tint: Color {
        switch workout.kind {
        case .tempo, .intervals, .hills: return .accentEnergy
        case .long: return .accentRecovery
        case .recovery: return .textTertiary
        default: return .accentSuccess
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(workout.weekday)
                        .font(.labelSM)
                        .tracking(1.1)
                        .foregroundStyle(Color.textSecondary)
                    Text(workout.date)
                        .font(.headingMD)
                }
                Spacer()
                if workout.isComplete {
                    RunSmartIconMark(size: 24, tint: .accentSuccess, selected: true)
                }
            }
            Spacer(minLength: 0)
            RunSmartIconMark(size: 36, tint: tint)
                .frame(maxWidth: .infinity)
            Text(workout.title)
                .font(.bodyMD.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.78)
            Text(workout.distance)
                .font(.metricSM)
                .monospacedDigit()
                .foregroundStyle(Color.textPrimary)
        }
        .padding(14)
        .frame(width: 96, height: 180, alignment: .leading)
        .background(Color.surfaceCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(workout.isToday ? tint : Color.border, lineWidth: workout.isToday ? 1.5 : 1)
        )
        .shadow(color: workout.isToday ? tint.opacity(0.24) : .clear, radius: 14)
        .opacity(workout.isComplete ? 0.64 : 1)
    }
}

private struct PlanProgressSection: View {
    var goal: GoalSummary
    var challenge: ChallengeSummary
    var trainingLoad: TrainingLoadSnapshot
    var runs: [RecordedRun]
    var summary: ProfileOptimizationSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            GlassCard(cornerRadius: 20, padding: 14, glow: .accentPrimary) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Goal Aligned", trailing: goal.daysRemaining.map { "\($0)d left" })
                    Text(goal.title)
                        .font(.title2.bold())
                    Text(goal.detail)
                        .font(.callout)
                        .foregroundStyle(Color.textSecondary)
                    ProgressView(value: goal.progress)
                        .tint(Color.accentPrimary)
                    HStack {
                        StatusChip(text: goal.target, symbol: "flag.checkered")
                        StatusChip(text: goal.trendLabel, symbol: "chart.line.uptrend.xyaxis", tint: .accentSuccess)
                    }
                }
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                // Real values only (Stage 4): no example sparklines; an empty list draws none.
                ParityMetricCard(title: "Challenge", value: challenge.dayLabel, detail: challenge.title, symbol: "trophy.fill", tint: .accentAmber, values: [])
                ParityMetricCard(title: "Consistency", value: summary.consistency.value, detail: summary.consistency.detail, symbol: "checkmark.seal.fill", tint: .accentSuccess, values: summary.consistency.sparkline ?? [])
                ParityMetricCard(title: "Base", value: summary.base.value, detail: summary.base.detail, symbol: "waveform.path.ecg", tint: .accentRecovery, values: summary.base.sparkline ?? [])
                ParityMetricCard(title: "Runs", value: "\(runs.count)", detail: "Recent synced and recorded runs", symbol: "figure.run", tint: .accentPrimary, values: summary.consistency.sparkline ?? [])
            }
        }
    }
}

private struct PlanActionGrid: View {
    var onAdd: () -> Void
    var onCoach: () -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            PlanActionTile(title: "Add", detail: "Log a run or plan a workout", symbol: "plus.circle.fill", action: onAdd)
            PlanActionTile(title: "Coach", detail: "Ask about the week", symbol: "sparkles", action: onCoach)
        }
    }
}

private struct PlanActionTile: View {
    var title: String
    var detail: String
    var symbol: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ContentCard {
                HStack(spacing: 10) {
                    RunSmartIconMark(size: 38, tint: .accentPrimary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.headline)
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(Color.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 58)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct ChallengePlanCard: View {
    var challenge: ChallengeSummary
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HeroCard(accent: .accentAmber, cornerRadius: 20, padding: 14) {
                HStack(spacing: 14) {
                    OrganicProgressRing(value: challenge.progress, title: "\(Int(challenge.progress * 100))%", subtitle: "done", tint: .accentAmber)
                        .frame(width: 96, height: 96)
                    VStack(alignment: .leading, spacing: 6) {
                        SectionLabel(title: "Active Challenge", trailing: challenge.dayLabel)
                        Text(challenge.title)
                            .font(.title3.bold())
                        Text(challenge.detail)
                            .font(.callout)
                            .foregroundStyle(Color.textSecondary)
                    }
                    Spacer()
                    RunSmartIconMark(size: 24, tint: .textSecondary)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

struct RecoveryInsightPlanCard: View {
    var recovery: RecoverySnapshot
    var trainingLoad: TrainingLoadSnapshot

    var body: some View {
        GlassCard(cornerRadius: 20, padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(title: "Recovery Recommendations", trailing: trainingLoad.loadLabel)
                Text(recovery.recommendation)
                    .font(.callout)
                    .foregroundStyle(Color.textPrimary.opacity(0.86))
                HStack(spacing: 8) {
                    StatusChip(text: "Sleep \(recovery.sleep)", symbol: "moon.fill", tint: .accentMagenta)
                    StatusChip(text: "HRV \(recovery.hrv)", symbol: "heart.fill", tint: .accentSuccess)
                }
            }
        }
    }
}
