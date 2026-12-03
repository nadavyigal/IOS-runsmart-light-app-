import SwiftUI

struct TodayTabView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.runSmartServices) private var services
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var session: SupabaseSession
    @EnvironmentObject private var planGeneration: PlanGenerationStore
    /// Story 3.3: the coach layer renders only while this gate is active.
    @EnvironmentObject private var coachPresence: CoachPresence
    @EnvironmentObject private var athleteFeedback: AthleteFeedbackStore

    @State private var recommendation = TodayRecommendation.placeholder
    @State private var routes: [RouteSuggestion] = []
    @State private var routeRecommendation = RouteRecommendation.unavailable(.noRoutes)
    @State private var weekWorkouts: [WorkoutSummary] = []
    @State private var nextWorkouts: [WorkoutSummary] = []
    @State private var runReports: [RunReportSummary] = []
    @State private var activePlan: TrainingPlanSnapshot?
    @State private var planConfirmedMissing = false
    @State private var recentRuns: [RecordedRun] = []
    /// Computed once per runs load: run load parses GPS routes, too heavy for every redraw.
    @State private var loadMetrics = TrainingLoadMetrics(acuteLoad: 0, chronicLoad: 0, acwr: nil, status: .insufficientData)
    @State private var recovery: RecoverySnapshot = .loading
    @State private var activeChallenge: ChallengeSummary = .loading
    @State private var challengeLoaded = false
    @State private var wellnessTrends: WellnessTrendSeries = .empty
    @State private var healthSummary: HealthDailySummary = .empty
    @State private var isStriver = false
    @State private var weeklySummary: WeeklyProgressSummary? = nil
    @State private var weeklySummaryFetchedKey: String = ""    // ISO week key of last fetch attempt
    @State private var pendingLoadTask: Task<Void, Never>?
    /// Opening a coach note's run. Cancelled by a newer Read or by leaving Today.
    @State private var coachNoteOpenTask: Task<Void, Never>?
    // Adaptive Coach: dismissal persists 24h (policy-enforced); shown-event
    // dedupes per prompt so a scroll away and back doesn't double-count.
    @AppStorage("runsmart.adaptiveCoach.lastDismissedAt") private var adaptiveCoachDismissedAt: Double = 0
    @State private var adaptiveCoachShownFor: AdaptiveCoachPrompt?
    @State private var showNameSheet = false
    @State private var namePromptDismissed = false

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<21: return "Good evening"
        default: return "Hey"
        }
    }

    var body: some View {
        let resolvedState = todayState
        let primaryWorkout = resolvedState.primaryWorkout
        let todayRoute = resolvedState.showsTodayRoute ? routeRecommendation.route ?? routes.first : nil
        let explanation = todayExplanation

        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 14) {
                header

                if showsNamePrompt {
                    RunnerNamePromptCard(
                        onAdd: { showNameSheet = true },
                        onDismiss: dismissNamePrompt
                    )
                }

                // A5 reading order: "Coached by" strip, coach cards, then the AI message
                // and today's workout below. Nothing here without an active link.
                if let coachLayer {
                    TodayCoachSection(
                        layer: coachLayer,
                        onRead: readCoachNote,
                        onMore: { router.open(.myCoach) },
                        onRetry: { Task { await refreshCoachWelcome(reload: true) } }
                    )
                }

                if RunSmartFeatureFlags.adaptiveCoachEnabled, let prompt = adaptiveCoachPrompt {
                    AdaptiveCoachCard(
                        prompt: prompt,
                        onReview: { reviewAdaptiveCoachPrompt(prompt) },
                        onDismiss: { dismissAdaptiveCoachPrompt(prompt) }
                    )
                    .onAppear {
                        if adaptiveCoachShownFor != prompt {
                            adaptiveCoachShownFor = prompt
                            RunSmartAnalytics.adaptiveCoachShown(trigger: prompt.trigger)
                        }
                    }
                }

                // Never leave Today blank while the coach builds the plan, and
                // keep the retry here rather than behind a vanished banner.
                if let card = PlanGenerationCard.resolve(
                    generation: planGeneration.state,
                    planConfirmedMissing: planConfirmedMissing,
                    hasCompletedOnboarding: session.hasCompletedOnboarding
                ) {
                    PlanGenerationStatusCard(card: card, onRetry: retryPlanGeneration)
                }

                if !weekWorkouts.isEmpty {
                    TodayWeekStripSection(workouts: weekWorkouts, weekRange: weekRangeLabel) { workout in
                        openWorkoutDetail(workout)
                    }
                    .runSmartStaggeredAppear(index: 0)
                }

                TodayWorkoutRecommendationCard(
                    state: resolvedState,
                    recommendation: recommendation,
                    workout: primaryWorkout,
                    plan: activePlan,
                    route: todayRoute,
                    onStart: { startRun(with: primaryWorkout) },
                    onReviewReport: openLatestReport,
                    onCoach: openTodayCoach,
                    onModify: openPlanAdjustment,
                    onSkip: { reschedule(primaryWorkout) },
                    onRoute: openRouteSelector,
                    coachName: CoachLockCopy.coachName(coachPresence.coach)
                )
                .runSmartStaggeredAppear(index: 1)
                .onAppear {
                    // WP-45: fires once, the first time a planned workout is
                    // actually seen — complements first_run_cta_viewed.
                    trackFirstWorkoutViewedIfNeeded(resolvedState)
                }
                // On cold start the card first appears as .noPlan while data
                // loads; onAppear won't re-fire when the kind flips, so also
                // observe the transition. trackFirstWorkoutViewed dedupes.
                .onChange(of: resolvedState.kind) {
                    trackFirstWorkoutViewedIfNeeded(resolvedState)
                }

                if let safety = recommendation.safetyExplanation {
                    SafetyExplanationCard(
                        explanation: safety,
                        onAction: { router.open(.amendWorkout(primaryWorkout)) }
                    )
                    .runSmartStaggeredAppear(index: 2)
                }

                if explanation.trigger != .normal || !explanation.isOnTrack {
                    PlanExplanationCard(
                        title: "Why this workout?",
                        explanation: explanation,
                        onAction: { handleExplanationAction(explanation, workout: primaryWorkout) }
                    )
                    .runSmartStaggeredAppear(index: 3)
                }

                if resolvedState.showsTodayRoute {
                    TodayRouteRecommendationCard(
                        recommendation: routeRecommendation,
                        workout: primaryWorkout,
                        onUseRoute: { route in startRun(with: primaryWorkout, route: route) },
                        onBrowseRoutes: openRouteSelector
                    )
                    .runSmartStaggeredAppear(index: 4)
                }

                if FlexWeekEntryPresentation.shouldShowTodayLink(
                    readiness: recommendation.readiness,
                    weekWorkouts: weekWorkouts
                ) {
                    FlexWeekTodayLink {
                        router.openFlexWeek(entryPoint: .todayLink)
                    }
                    .runSmartStaggeredAppear(index: 5)
                }

                if let latestReport = runReports.first {
                    LatestRunPreviewRow(report: latestReport) {
                        router.selectedTab = .report
                    }
                    .runSmartStaggeredAppear(index: 6)
                }

                if healthSummary.hasAnyData {
                    TodayHealthSummaryCard(summary: healthSummary)
                        .runSmartStaggeredAppear(index: 6)
                }

                if !nextWorkouts.isEmpty {
                    UpcomingRunsCard(workouts: nextWorkouts) { workout in
                        openWorkoutDetail(workout)
                    }
                    .runSmartStaggeredAppear(index: 7)
                }

                let isBeginnerChallenge = Beginner5KHabitTrack.isBeginnerFirst5K(profile: session.onboardingProfile)
                if (!challengeLoaded || !activeChallenge.isActive), isBeginnerChallenge {
                    Beginner5KHabitCard(track: habitTrack)
                        .runSmartStaggeredAppear(index: 8)
                } else if let summary = weeklySummary {
                    WeeklyProgressCard(
                        summary: summary,
                        onTapCoach: openTodayCoach
                    )
                    .runSmartStaggeredAppear(index: 8)
                }

                WeatherConditionsCard()
                    .runSmartStaggeredAppear(index: 9)

                if activeChallenge.isActive {
                    ChallengeProgressCard(challenge: activeChallenge, onTap: openChallenges)
                        .runSmartStaggeredAppear(index: 10)
                } else if challengeLoaded, isBeginnerChallenge {
                    ChallengeInviteCard(onEnrolled: scheduleLoad)
                        .runSmartStaggeredAppear(index: 10)
                }

                if isStriver {
                    TodayWellnessTrendCard(
                        trends: wellnessTrends,
                        onTapRecovery: { router.open(.recoveryDashboard) }
                    )
                    .runSmartStaggeredAppear(index: 11)
                }
            }
            .foregroundStyle(Color.textPrimary)
            .padding(.horizontal, 18)
            .padding(.top, 18)
            .padding(.bottom, 140)
        }
        .task {
            await loadData()
        }
        .task(id: session.currentUserID) {
            namePromptDismissed = RunnerNamePrompt.isDismissed(userID: session.currentUserID)
        }
        .sheet(isPresented: $showNameSheet) {
            RunnerNameSheet(currentName: session.onboardingProfile.displayName)
        }
        .task(id: coachPresence.coach?.id) {
            await refreshCoachWelcome()
        }
        // C7.8 P9: the one-time sharing notice. Nothing with v2 off.
        .coachConsentNotice()
        // C7.11: the one-time "no longer coached" line after a coach removal. Nothing with v2 off.
        .coachLinkNotice()
        // C7.10 P10: push pre-permission after P8 or P9 OK. Nothing with v2 off.
        .remotePushAthletePrimer()
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refreshCoachWelcome() } }
        }
        .onDisappear {
            // A report must not open over another tab after Today is gone.
            coachNoteOpenTask?.cancel()
            coachNoteOpenTask = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: .runSmartPlanDidChange)) { _ in
            scheduleLoad()
        }
        .onReceive(NotificationCenter.default.publisher(for: .runSmartRunsDidChange)) { _ in
            scheduleLoad()
        }
        .onReceive(NotificationCenter.default.publisher(for: .runSmartReportsDidChange)) { _ in
            scheduleLoad()
        }
        .onReceive(NotificationCenter.default.publisher(for: .runSmartHealthDidChange)) { _ in
            scheduleLoad()
        }
    }

    private func scheduleLoad() {
        pendingLoadTask?.cancel()
        pendingLoadTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await loadData()
        }
    }

    private func loadData() async {
        async let recommendationTask = services.todayRecommendation()
        async let weekTask = services.weeklyPlan()
        async let nextWorkoutsTask = services.nextWorkouts(limit: 3)
        async let reportsTask = services.latestRunReports(limit: 3)
        async let activePlanTask = services.activeTrainingPlan()
        async let runsTask = services.recentRuns()
        async let recoveryTask = services.recoverySnapshot()
        async let trendsTask = services.wellnessTrendSeries(days: 7)
        async let devicesTask = services.deviceStatuses()
        async let runnerTask = services.runnerProfile()
        async let challengeTask = services.activeChallenge()
        async let historyTask = TrainingAnalyticsHistory.load(from: services)
        let (rec, week, nw, reports, plan, runs, recov, trends, devices, runner, challenge, history) = await (
            recommendationTask,
            weekTask,
            nextWorkoutsTask,
            reportsTask,
            activePlanTask,
            runsTask,
            recoveryTask,
            trendsTask,
            devicesTask,
            runnerTask,
            challengeTask,
            historyTask
        )
        let resolvedState = TodayResolvedState.make(recommendation: rec, weekWorkouts: week, nextWorkouts: nw, recentRuns: runs)
        let workout = resolvedState.primaryWorkout
        let rts = await services.rankedRouteSuggestions(targetDistanceKm: nil)
        let health = await services.todayHealthSummary()
        let missing = plan == nil ? await services.isActivePlanConfirmedMissing() : false
        recommendation = rec
        routes = rts
        healthSummary = health
        routeRecommendation = RouteSuggestionRanker.recommendation(from: rts, workout: workout, fallbackDistanceLabel: rec.distance)
        weekWorkouts = week
        nextWorkouts = nw
        runReports = reports
        activePlan = plan
        planConfirmedMissing = missing
        recentRuns = runs
        // 120-day history, not the 14-day list: missing weeks must not read as rest.
        loadMetrics = history.loadMetrics()
        recovery = recov
        wellnessTrends = trends
        isStriver = StriverPersonaGate.isStriver(
            runner: runner,
            onboarding: session.onboardingProfile,
            devices: devices,
            runs: runs
        )
        activeChallenge = challenge
        challengeLoaded = true
        // Fetch once per ISO week; guard covers both nil result (zero runs) and populated result
        let currentWeekKey = WeeklyProgressSummary.currentISOWeekKey()
        if weeklySummaryFetchedKey != currentWeekKey {
            weeklySummaryFetchedKey = currentWeekKey
            weeklySummary = await services.generateWeeklySummary()
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 5) {
                Text(RunnerName.greeting(greeting, name: session.onboardingProfile.displayName))
                    .font(.displayMD)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                // The one-time card below asks first; after it is dismissed this link stays.
                if RunnerName.resolved(session.onboardingProfile.displayName) == nil, !showsNamePrompt {
                    Button("Add your name") { showNameSheet = true }
                        .font(.bodyMD.weight(.semibold))
                        .foregroundStyle(Color.accentPrimary)
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("today.addName")
                }
                // WP-44 S3: backends send "12 days", "12 day streak", or even
                // "3x/week" — bolting " day streak" onto the raw value produced
                // "12 days day streak" and mislabeled non-streak cadences.
                if let days = TrainingMetrics.streakDays(fromLabel: recommendation.streak), days > 0 {
                    Text("🔥 \(TrainingMetrics.streakLabel(days: days))")
                        .font(.bodyLG)
                        .foregroundStyle(Color.textSecondary)
                }
            }
            Spacer(minLength: 12)
            Button { router.openCoach(context: .today) } label: {
                Image(systemName: "sparkles")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.accentPrimary)
                    .frame(width: 34, height: 34)
                    .background(Color.accentPrimary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private func refreshCoachWelcome(reload: Bool = false) async {
        guard let link = coachPresence.coach else { return }
        await athleteFeedback.claimWelcome(for: link, refreshIfClaimed: reload)
    }

    private var coachLayer: TodayCoachLayer? {
        TodayCoachLayer.make(
            coach: coachPresence.coach,
            notes: athleteFeedback.notes,
            loadState: athleteFeedback.loadState,
            runs: recentRuns
        )
    }

    /// Read: records `read_at` (the card leaves Today), then opens the note's run or week.
    /// A run that isn't on this phone opens My coach, where the note stays listed.
    private func readCoachNote(_ note: AthleteFeedbackNote) {
        Task { await athleteFeedback.markRead([note]) }
        coachNoteOpenTask?.cancel()
        coachNoteOpenTask = nil
        switch CoachNoteDestination.of(note) {
        case .welcome:
            return
        case .week(let start):
            router.planFocusDate = start
            router.selectedTab = .plan
            return
        case .run:
            break
        }
        coachNoteOpenTask = Task {
            guard let run = await AthleteFeedbackOpening.resolveRun(note, services: services) else {
                if !Task.isCancelled { router.open(.myCoach) }
                return
            }
            let report = await services.runReport(for: run) ?? SupabaseRunSmartServices.reportSkeleton(for: run)
            guard !Task.isCancelled else { return }
            router.open(.runReportDetail(report, run: run))
        }
    }

    private var todayState: TodayResolvedState {
        TodayResolvedState.make(
            recommendation: recommendation,
            weekWorkouts: weekWorkouts,
            nextWorkouts: nextWorkouts,
            recentRuns: recentRuns
        )
    }

    private var plannedTodayWorkout: WorkoutSummary? {
        nextWorkouts.first(where: { $0.isToday }) ?? weekWorkouts.first(where: { Calendar.current.isDateInToday($0.scheduledDate) })
    }

    private var todayExplanation: PlanExplanation {
        PlanExplanation.make(
            activePlan: activePlan,
            todayWorkout: plannedTodayWorkout,
            weekWorkouts: weekWorkouts,
            nextWorkouts: nextWorkouts,
            recentRuns: recentRuns,
            recovery: recovery,
            recommendation: recommendation
        )
    }

    private var habitTrack: Beginner5KHabitTrack {
        Beginner5KHabitTrack.make(
            weekWorkouts: weekWorkouts,
            activePlan: activePlan
        )
    }

    private func handleExplanationAction(_ explanation: PlanExplanation, workout: WorkoutSummary) {
        switch explanation.trigger {
        case .missedWorkout:
            if let reason = FlexWeekEntryPresentation.preselectedMissedReason(from: weekWorkouts) {
                router.openFlexWeek(preselectedReason: reason, entryPoint: .missedWorkoutReschedule)
            } else {
                router.openFlexWeek(entryPoint: .planExplanation)
            }
        case .lowRecovery:
            router.open(.amendWorkout(workout))
        case .extraRun:
            router.openFlexWeek(entryPoint: .planExplanation)
        case .normal where explanation.action == "Set a goal":
            router.open(.goalWizard)
        default:
            openTodayCoach()
        }
    }

    private func openChallenges() {
        router.open(.challenges)
    }

    private func openTodayCoach() {
        router.openCoach(context: .today)
    }

    private func trackFirstWorkoutViewedIfNeeded(_ state: TodayResolvedState) {
        guard state.kind == .plannedToday || state.kind == .upNext else { return }
        Analytics.trackFirstWorkoutViewed(workoutType: state.primaryWorkout.kind.rawValue)
    }

    /// Rebuilds the plan from the saved profile without leaving Today
    /// (WP-43 S1). Uses the same request the onboarding completion builds.
    private func retryPlanGeneration() {
        planGeneration.markGenerating()
        Task {
            let request = TrainingGoalRequest.onboardingDefault(from: session.onboardingProfile)
            _ = await services.saveTrainingGoal(request)
        }
    }

    private func openWorkoutDetail(_ workout: WorkoutSummary) {
        router.open(.workoutDetail(workout))
    }

    private func openPlanAdjustment() {
        router.openFlexWeek(entryPoint: .todayLink)
    }

    private var adaptiveCoachPrompt: AdaptiveCoachPrompt? {
        AdaptiveCoachPolicy.prompt(
            weekWorkouts: weekWorkouts,
            readiness: recommendation.readiness > 0 ? recommendation.readiness : recovery.readiness,
            loadMetrics: loadMetrics,
            lastDismissedAt: adaptiveCoachDismissedAt > 0
                ? Date(timeIntervalSince1970: adaptiveCoachDismissedAt)
                : nil
        )
    }

    private func reviewAdaptiveCoachPrompt(_ prompt: AdaptiveCoachPrompt) {
        RunSmartAnalytics.adaptiveCoachAction(.review, trigger: prompt.trigger)
        let entryPoint: FlexWeekEntryPoint = prompt.trigger == .missedWorkout
            ? .missedWorkoutReschedule
            : .todayLink
        router.openFlexWeek(preselectedReason: prompt.reason, entryPoint: entryPoint)
    }

    private func dismissAdaptiveCoachPrompt(_ prompt: AdaptiveCoachPrompt) {
        RunSmartAnalytics.adaptiveCoachAction(.dismiss, trigger: prompt.trigger)
        adaptiveCoachDismissedAt = Date().timeIntervalSince1970
    }

    private func openRouteSelector() {
        router.open(.routeSelector)
    }

    private func openReportDetail(_ detail: RunReportDetail) {
        router.open(.runReportDetail(detail))
    }

    private func reschedule(_ workout: WorkoutSummary) {
        router.open(.reschedule(workout))
    }

    private func startRun(with workout: WorkoutSummary) {
        Analytics.trackPlanRunCTATapped(
            source: todayState.kind == .upNext ? "today_up_next" : "today_planned",
            workoutType: workout.kind.rawValue,
            scheduledToday: Calendar.current.isDateInToday(workout.scheduledDate),
            hasPriorRuns: !recentRuns.isEmpty
        )
        router.startRun(with: workout)
    }

    private func startRun(with workout: WorkoutSummary, route: RouteSuggestion) {
        Analytics.trackRouteUsedForRun(routeKind: route.kind.rawValue, source: "today_card")
        router.startRun(with: workout, route: route)
    }

    private func openLatestReport() {
        if let detail = runReports.first?.toDetail() {
            openReportDetail(detail)
        } else {
            openTodayCoach()
        }
    }

    private var showsNamePrompt: Bool {
        RunnerNamePrompt.shouldShow(
            name: session.onboardingProfile.displayName,
            hasCompletedOnboarding: session.hasCompletedOnboarding,
            dismissed: namePromptDismissed
        )
    }

    private func dismissNamePrompt() {
        RunnerNamePrompt.dismiss(userID: session.currentUserID)
        withAnimation(.easeOut(duration: 0.2)) { namePromptDismissed = true }
    }

    private var weekRangeLabel: String {
        let calendar = Calendar.current
        let today = Date()
        guard let start = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: today)),
              let end = calendar.date(byAdding: .day, value: 6, to: start) else { return "" }
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return "\(formatter.string(from: start)) - \(formatter.string(from: end))"
    }
}

struct SafetyExplanationCard: View {
    var explanation: SafetyExplanation
    var onAction: (() -> Void)?

    private let tint = Color.accentAmber

    private var symbol: String {
        switch explanation.kind {
        case .readinessGate: "shield.fill"
        case .lowBodyBattery: "battery.25"
        case .lowHRV: "waveform.path.ecg"
        case .restAdvised: "moon.fill"
        }
    }

    var body: some View {
        RunSmartPanel(cornerRadius: 20, padding: 16, accent: tint) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: symbol)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Color.black)
                        .frame(width: 34, height: 34)
                        .background(tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(explanation.headline)
                            .font(.bodyLG.weight(.semibold))
                            .foregroundStyle(Color.textPrimary)
                        Text("Coach safety check")
                            .font(.labelSM)
                            .foregroundStyle(Color.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)
                }

                Text(explanation.coachVoice)
                    .font(.bodyMD)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Text(explanation.evidence)
                    .font(.labelSM)
                    .foregroundStyle(Color.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)

                if let action = explanation.action, let onAction {
                    Button(action: onAction) {
                        HStack {
                            Text(action)
                                .font(.bodyMD.weight(.bold))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                        }
                        .foregroundStyle(tint)
                        .padding(.horizontal, 12)
                        .frame(height: 44)
                        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(tint.opacity(0.28), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct PlanExplanationCard: View {
    var title: String
    var explanation: PlanExplanation
    var onAction: (() -> Void)?

    private var tint: Color {
        switch explanation.trigger {
        case .lowRecovery, .missedWorkout: .accentAmber
        case .extraRun, .importedActivity, .completedRun: .accentRecovery
        case .normal, .manualEdit: .accentPrimary
        }
    }

    private var symbol: String {
        switch explanation.trigger {
        case .lowRecovery: "heart.text.square.fill"
        case .missedWorkout: "calendar.badge.exclamationmark"
        case .extraRun, .completedRun, .importedActivity: "figure.run.circle.fill"
        case .manualEdit: "slider.horizontal.3"
        case .normal: "checkmark.seal.fill"
        }
    }

    var body: some View {
        RunSmartPanel(cornerRadius: 20, padding: 16, accent: tint) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: symbol)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Color.black)
                        .frame(width: 34, height: 34)
                        .background(tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.bodyLG.weight(.semibold))
                            .foregroundStyle(Color.textPrimary)
                        Text("\(explanation.trigger.displayName) · \(explanation.source.displayName)")
                            .font(.labelSM)
                            .foregroundStyle(Color.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)
                }

                Text(explanation.evidence)
                    .font(.bodyMD)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Text(explanation.recommendation)
                    .font(.bodyMD.weight(.semibold))
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                if let action = explanation.action, let onAction {
                    Button(action: onAction) {
                        HStack {
                            Text(action)
                                .font(.bodyMD.weight(.bold))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                        }
                        .foregroundStyle(tint)
                        .padding(.horizontal, 12)
                        .frame(height: 44)
                        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(tint.opacity(0.28), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct TodayRouteRecommendationCard: View {
    var recommendation: RouteRecommendation
    var workout: WorkoutSummary
    var onUseRoute: (RouteSuggestion) -> Void
    var onBrowseRoutes: () -> Void

    var body: some View {
        RunSmartPanel(cornerRadius: 20, padding: 16, accent: .accentRecovery) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: recommendation.isAvailable ? "map.fill" : "map")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Color.black)
                        .frame(width: 34, height: 34)
                        .background(Color.accentRecovery, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Route for Today")
                            .font(.bodyLG.weight(.semibold))
                            .foregroundStyle(Color.textPrimary)
                        Text(workout.title)
                            .font(.labelSM)
                            .foregroundStyle(Color.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)

                    if recommendation.isAvailable {
                        StatusChip(text: "\(recommendation.fitScore)% fit", tint: .accentRecovery)
                    }
                }

                if let route = recommendation.route {
                    VStack(alignment: .leading, spacing: 9) {
                        Text(route.name)
                            .font(.headingMD)
                            .foregroundStyle(Color.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)

                        if let attribution = route.sourceAttribution {
                            Text(attribution)
                                .font(.caption)
                                .foregroundStyle(Color.textTertiary)
                        }

                        Text(recommendation.reason)
                            .font(.bodyMD)
                            .foregroundStyle(Color.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 8) {
                            routeChip(text: String(format: "%.1f km", route.distanceKm), symbol: "point.topleft.down.curvedto.point.bottomright.up")
                            routeChip(text: difficultyLabel(for: route), symbol: "speedometer")
                            routeChip(text: route.points.isEmpty ? "Map limited" : "Map ready", symbol: route.points.isEmpty ? "exclamationmark.triangle" : "checkmark.circle")
                        }

                        if let warning = recommendation.warning {
                            Label(warning, systemImage: "info.circle")
                                .font(.caption)
                                .foregroundStyle(Color.textTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Button { onUseRoute(route) } label: {
                            HStack {
                                Text("Use This Route")
                                    .font(.bodyMD.weight(.bold))
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.bold))
                            }
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 14)
                            .frame(height: 46)
                            .background(Color.accentRecovery, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    let unavailable = recommendation.unavailableReason ?? .noRoutes
                    VStack(alignment: .leading, spacing: 10) {
                        Text(unavailable.title)
                            .font(.headingMD)
                            .foregroundStyle(Color.textPrimary)
                        Text(unavailable.message)
                            .font(.bodyMD)
                            .foregroundStyle(Color.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button(action: onBrowseRoutes) {
                            HStack {
                                Text("Browse Routes")
                                    .font(.bodyMD.weight(.bold))
                                Spacer()
                                Image(systemName: "map")
                            }
                            .foregroundStyle(Color.accentRecovery)
                            .padding(.horizontal, 12)
                            .frame(height: 44)
                            .background(Color.accentRecovery.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.accentRecovery.opacity(0.28), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func routeChip(text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.78)
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(Color.surfaceBase.opacity(0.42), in: Capsule())
    }

    private func difficultyLabel(for route: RouteSuggestion) -> String {
        switch route.elevationGainMeters {
        case ...50:
            return "Easy"
        case ...150:
            return "Rolling"
        default:
            return "Hilly"
        }
    }
}

private struct TodayWeekStripSection: View {
    var workouts: [WorkoutSummary]
    var weekRange: String
    var onWorkout: (WorkoutSummary) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("This Week")
                    .font(.headingLG)
                    .foregroundStyle(Color.textPrimary)
                Spacer(minLength: 12)
                Text(weekRange)
                    .font(.bodyMD)
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(1)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(workouts) { workout in
                        Button { onWorkout(workout) } label: {
                            WorkoutDayCard(workout: workout)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.leading, 1)
                .padding(.trailing, 18)
                .padding(.vertical, 8)
            }
        }
    }
}

private struct TodayWorkoutRecommendationCard: View {
    var state: TodayResolvedState
    var recommendation: TodayRecommendation
    var workout: WorkoutSummary
    var plan: TrainingPlanSnapshot?
    var route: RouteSuggestion?
    var onStart: () -> Void
    var onReviewReport: () -> Void
    var onCoach: () -> Void
    var onModify: () -> Void
    var onSkip: () -> Void
    var onRoute: () -> Void
    /// C8.2 AC4: shown on a coach-set workout as "From {Coach}" / "Set by {Coach}".
    var coachName: String = CoachLockCopy.fallbackCoachName

    @State private var isExpanded = false

    private var display: TodayWorkoutDisplayModel {
        TodayWorkoutDisplayModel.make(recommendation: recommendation, workout: workout, plan: plan)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                Text(state.headline)
                    .font(.headingLG)
                Spacer()
                Text(display.weekLabel)
                    .font(.bodyMD.weight(.black))
                    .foregroundStyle(Color.accentPrimary)
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background(Color.accentPrimary.opacity(0.12), in: Capsule())
                    .overlay(Capsule().stroke(Color.accentPrimary.opacity(0.35), lineWidth: 1))
            }

            RunSmartPanel(cornerRadius: 26, padding: 0, accent: .accentPrimary) {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top, spacing: 14) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(display.workoutType)
                                .font(.labelSM)
                                .tracking(2)
                                .foregroundStyle(Color.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                            Text(display.title)
                                .font(.displayLG)
                                .foregroundStyle(Color.textPrimary)
                                .lineLimit(2)
                                .minimumScaleFactor(0.72)
                            if workout.coachLocked {
                                CoachLockTag(coachName: coachName, fromCoach: workout.coachCreated)
                            }
                        }

                        Spacer(minLength: 0)

                        Image(systemName: workout.kind.symbol)
                            .font(.system(size: 34, weight: .black))
                            .foregroundStyle(Color.accentPrimary)
                            .frame(width: 74, height: 74)
                            .background(Color.accentPrimary.opacity(0.12), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 22, style: .continuous)
                                    .stroke(Color.accentPrimary.opacity(0.45), lineWidth: 1.5)
                            )
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            StatusChip(text: display.distance, tint: .accentPrimary)
                            StatusChip(text: display.targetPace, tint: .accentEnergy)
                            StatusChip(text: display.intensity, tint: .accentRecovery)
                        }
                    }

                    HStack(spacing: 10) {
                        TodayWorkoutMetricTile(title: "Duration", value: display.duration)
                        TodayWorkoutMetricTile(title: "Target Pace", value: display.targetPace)
                        TodayWorkoutMetricTile(title: "Intensity", value: display.intensity)
                    }

                    if let rationale = recommendation.rationale, !rationale.isEmpty {
                        Text(rationale)
                            .font(.subheadline)
                            .foregroundStyle(Color.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 2)
                    }

                    if let guidance = state.restDayGuidance {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("HOW TO RECOVER")
                                .font(.labelSM)
                                .tracking(1.1)
                                .foregroundStyle(Color.textSecondary)
                            ForEach(guidance, id: \.self) { line in
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.subheadline)
                                        .foregroundStyle(Color.accentRecovery)
                                    Text(line)
                                        .font(.bodyMD)
                                        .foregroundStyle(Color.textPrimary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.accentRecovery.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    Button {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                            isExpanded.toggle()
                        }
                        // WP-45: measures whether the coaching insight is
                        // actually consumed, not just rendered.
                        if isExpanded {
                            Analytics.trackInsightExpanded(surface: "workout_breakdown")
                        }
                    } label: {
                        HStack {
                            Text("Workout Breakdown")
                                .font(.bodyLG.weight(.bold))
                                .foregroundStyle(Color.textPrimary)
                            Spacer()
                            Text(isExpanded ? "COLLAPSE" : "EXPAND")
                                .font(.labelSM)
                                .tracking(1.0)
                                .foregroundStyle(Color.textSecondary)
                            Image(systemName: "chevron.down")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color.textSecondary)
                                .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        }
                        .padding(.horizontal, 16)
                        .frame(height: 64)
                        .background(Color.surfaceBase.opacity(0.34), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    if isExpanded {
                        VStack(spacing: 10) {
                            ForEach(display.steps) { step in
                                TodayWorkoutStepRow(step: step)
                            }
                            if display.steps.isEmpty {
                                Text("Coach details will appear once the workout structure is available.")
                                    .font(.bodyMD)
                                    .foregroundStyle(Color.textSecondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    Button(action: primaryAction) {
                        Label(state.primaryActionTitle, systemImage: primaryActionSymbol)
                    }
                    .buttonStyle(NeonButtonStyle())

                    if state.showsStartAction {
                        HStack(spacing: 20) {
                            Button("Modify", action: onModify)
                            Spacer()
                            Button(route == nil ? "Route" : route!.name, action: onRoute)
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                            // C8.5 AC 5: skip/move on a coach-set row comes with C8.15.
                            if !workout.coachLocked {
                                Spacer()
                                Button("Skip", action: onSkip)
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                    } else if let upNext = state.upNextWorkout, state.kind == .completedToday {
                        HStack(spacing: 8) {
                            Image(systemName: "calendar")
                                .font(.caption.weight(.bold))
                            Text("Up next: \(upNext.title)")
                                .lineLimit(1)
                                .minimumScaleFactor(0.74)
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                    }
                }
                .padding(18)
            }
        }
    }

    private var primaryActionSymbol: String {
        switch state.kind {
        case .completedToday:
            return "chart.xyaxis.line"
        case .plannedToday, .upNext:
            return "play.fill"
        default:
            return "sparkles"
        }
    }

    private func primaryAction() {
        switch state.kind {
        case .completedToday:
            onReviewReport()
        case .plannedToday, .upNext:
            onStart()
        default:
            onCoach()
        }
    }
}

private struct TodayWorkoutMetricTile: View {
    var title: String
    var value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.labelSM)
                .tracking(1.1)
                .foregroundStyle(Color.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(value)
                .font(.headingMD)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
        .padding(.horizontal, 14)
        .background(Color.surfaceCard.opacity(0.78), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.border, lineWidth: 1))
    }
}

private struct TodayWorkoutStepRow: View {
    var step: WorkoutStep

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(step.tint)
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 3) {
                Text(step.title)
                    .font(.bodyMD.weight(.semibold))
                Text("\(step.duration) · \(step.target)")
                    .font(.caption)
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.surfaceCard.opacity(0.58), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct TodayWellnessTrendCard: View {
    var trends: WellnessTrendSeries
    var onTapRecovery: () -> Void

    var body: some View {
        Button(action: onTapRecovery) {
            ContentCard {
                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel(title: "Wearable Trends", trailing: "7 days")
                    trendRow(
                        title: "HRV",
                        value: trends.latestHRVDisplay,
                        attribution: trends.latestHRVSource.attributionLabel,
                        summary: trends.hrvTrendSummary,
                        bars: trends.hrvBars,
                        tint: .accentHeart
                    )
                    trendRow(
                        title: "Readiness",
                        value: trends.latestReadinessDisplay,
                        summary: trends.readinessTrendSummary,
                        bars: trends.readinessBars,
                        tint: .accentPrimary
                    )
                }
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func trendRow(title: String, value: String, attribution: String? = nil, summary: String, bars: [CGFloat], tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headingMD)
                    if let attribution {
                        Text(attribution)
                            .font(.caption)
                            .foregroundStyle(Color.textTertiary)
                    }
                }
                Spacer()
                Text(value)
                    .font(.metricXS)
                    .monospacedDigit()
                    .foregroundStyle(tint)
            }
            Text(summary)
                .font(.caption)
                .foregroundStyle(Color.textSecondary)
            if bars.isEmpty {
                Text("Need more synced days")
                    .font(.caption)
                    .foregroundStyle(Color.textTertiary)
            } else {
                MetricBars(values: bars, tint: tint)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            attribution.map { "\(title), \($0), \(value), \(summary)" }
                ?? "\(title), \(value), \(summary)"
        )
    }
}

private struct LatestRunPreviewRow: View {
    var report: RunReportSummary
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            ContentCard {
                HStack(spacing: 12) {
                    RunSmartIconMark(size: 34, tint: .accentPrimary)

                    VStack(alignment: .leading, spacing: 4) {
                        SectionLabel(title: "Latest Run")
                        Text(report.title)
                            .font(.bodyLG.weight(.semibold))
                            .foregroundStyle(Color.textPrimary)
                            .lineLimit(1)
                        Text("\(report.dateLabel) - \(report.distance) - \(report.pace)")
                            .font(.labelSM)
                            .foregroundStyle(Color.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }

                    Spacer(minLength: 0)

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.textTertiary)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Latest run, \(report.title), \(report.dateLabel), \(report.distance), \(report.pace)")
    }
}

struct RecentRunReportsCard: View {
    var reports: [RunReportSummary]
    var onTap: (RunReportSummary) -> Void

    var body: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(title: "Recent Run Reports")
                ForEach(reports) { report in
                    Button { onTap(report) } label: {
                        HStack(spacing: 12) {
                            RunSmartIconMark(size: 32, tint: .accentPrimary)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(report.title)
                                    .font(.bodyMD.weight(.semibold))
                                    .foregroundStyle(Color.textPrimary)
                                Text("\(report.dateLabel) - \(report.distance) - \(report.pace)")
                                    .font(.labelSM)
                                    .foregroundStyle(Color.textSecondary)
                                    .lineLimit(1)
                                Text(report.insight)
                                    .font(.caption)
                                    .foregroundStyle(Color.textTertiary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if report.hasGeneratedReport, report.score > 0 {
                                Text("\(report.score)")
                                    .font(.caption.bold())
                                    .foregroundStyle(Color.black)
                                    .frame(width: 30, height: 30)
                                    .background(Color.accentPrimary, in: Circle())
                            } else if !report.hasGeneratedReport {
                                Text("Generate")
                                    .font(.caption2.bold())
                                    .foregroundStyle(Color.accentPrimary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

extension RunReportSummary {
    func toDetail() -> RunReportDetail? {
        guard let runID else { return nil }
        return RunReportDetail(
            id: id,
            runID: runID,
            title: title,
            dateLabel: dateLabel,
            source: source.isEmpty ? "RunSmart" : source,
            distance: distance,
            duration: duration,
            averagePace: pace,
            averageHeartRate: averageHeartRate,
            coachScore: score > 0 ? score : nil,
            notes: CoachRunNotes(
                summary: insight,
                effort: "Open the source activity to regenerate detailed effort notes if needed.",
                recovery: "No recovery note stored.",
                nextSessionNudge: "No next-run recommendation stored."
            ),
            structuredNextWorkout: nil,
            isGenerated: isGenerated
        )
    }
}

struct InsightCard: View {
    var title: String
    var message: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ContentCard {
                HStack(spacing: 14) {
                    Image(systemName: "sparkles")
                        .font(.title3)
                        .foregroundStyle(Color.black)
                        .frame(width: 42, height: 42)
                        .background(Color.accentPrimary, in: Circle())
                    VStack(alignment: .leading, spacing: 5) {
                        SectionLabel(title: title)
                        Text(message)
                            .font(.bodyMD)
                            .foregroundStyle(Color.textPrimary.opacity(0.88))
                            .lineLimit(3)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(Color.textSecondary)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

struct CoachBubble: View {
    var message: CoachMessage

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.isUser { Spacer(minLength: 44) } else { CoachAvatar(size: 30) }
            VStack(alignment: message.isUser ? .trailing : .leading, spacing: 4) {
                Text(message.text)
                    .font(.bodyMD)
                    .foregroundStyle(message.isUser ? Color.black : Color.textPrimary)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .background(message.isUser ? Color.accentPrimary : Color.surfaceCard)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(message.isUser ? .clear : Color.border)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text(message.time)
                    .font(.caption2)
                    .foregroundStyle(Color.textTertiary)
            }
            if message.isUser { CoachAvatar(size: 30) } else { Spacer(minLength: 44) }
        }
    }
}

struct UpcomingRunsCard: View {
    var workouts: [WorkoutSummary]
    var onTap: (WorkoutSummary) -> Void

    var body: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(title: "Next Runs")
                ForEach(workouts) { workout in
                    Button { onTap(workout) } label: {
                        UpcomingRunRow(workout: workout)
                    }
                    .buttonStyle(.plain)
                    if workout.id != workouts.last?.id {
                        Divider().background(Color.border)
                    }
                }
            }
        }
    }
}

struct UpcomingRunRow: View {
    var workout: WorkoutSummary

    private var dateLabel: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE d MMM"
        return formatter.string(from: workout.scheduledDate)
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: workout.kind.symbol)
                .font(.body)
                .foregroundStyle(Color.accentPrimary)
                .frame(width: 32, height: 32)
                .background(Color.surfaceElevated, in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(workout.title)
                    .font(.bodyMD.weight(.semibold))
                    .foregroundStyle(Color.textPrimary)
                HStack(spacing: 6) {
                    Text(dateLabel)
                        .font(.labelSM)
                        .foregroundStyle(Color.textSecondary)
                    Text("-")
                        .foregroundStyle(Color.textTertiary)
                    Text(workout.distance)
                        .font(.labelSM)
                        .foregroundStyle(Color.textSecondary)
                    if let pace = StructuredWorkoutFactory.derivedPaceLabel(workout: workout) {
                        Text("-")
                            .foregroundStyle(Color.textTertiary)
                        Text(pace)
                            .font(.labelSM)
                            .foregroundStyle(Color.textSecondary)
                    }
                }
                if !workout.detail.isEmpty {
                    Text(workout.detail)
                        .font(.caption)
                        .foregroundStyle(Color.textTertiary)
                        .lineLimit(1)
                }
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(Color.textTertiary)
        }
    }
}

private struct TodayHealthSummaryCard: View {
    var summary: HealthDailySummary

    var body: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(title: "Today's activity")
                // HealthKit-sourced metrics → attributed to Apple Health (conservative source policy).
                Text("Apple Health")
                    .font(.labelSM)
                    .foregroundStyle(Color.textTertiary)

                HStack(spacing: 12) {
                    metric(value: summary.stepsDisplay, label: "STEPS", symbol: "figure.walk", tint: .accentPrimary)
                    metric(value: summary.caloriesDisplay, label: "ACTIVE KCAL", symbol: "flame.fill", tint: .accentEnergy)
                    metric(value: summary.sleepDisplay, label: "SLEEP", symbol: "bed.double.fill", tint: .accentRecovery)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Today's activity from Apple Health. Steps \(summary.stepsDisplay), active calories \(summary.caloriesDisplay), sleep \(summary.sleepDisplay).")
    }

    private func metric(value: String, label: String, symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol)
                .font(.headline)
                .foregroundStyle(tint)
            Text(value)
                .font(.metricSM)
                .monospacedDigit()
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.labelSM)
                .tracking(0.8)
                .foregroundStyle(Color.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
