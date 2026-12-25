import SwiftUI

struct TodayTabView: View {
    /// P4.2: a coach's athletes, on top of everything. Nil for everyone else, who see no change.
    var coachSection: AnyView? = nil
    /// P4.2: false for a coach with no plan of their own. Today is then the athletes only.
    var showsOwnRun = true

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
    @State private var pendingLoadTask: Task<Void, Never>?
    /// The newest load. An older one that answers late, after an offline launch, is dropped.
    @State private var newestLoad = 0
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
        let planCard = PlanGenerationCard.resolve(
            generation: planGeneration.state,
            planConfirmedMissing: planConfirmedMissing,
            hasCompletedOnboarding: session.hasCompletedOnboarding
        )
        // No plan, so no workout, no "week 1 of 8" and no reasons for either.
        let hasNoWorkout = planCard?.replacesWorkout(resolvedState.kind) ?? false

        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: RunSmartSpacing.cardGap) {
                if let coachSection {
                    // P4.2: athletes first. Coach Today has its own header ("Today, Thu 3 Dec").
                    coachSection
                    if showsOwnRun {
                        SectionLabel(title: CoachTodayOwnRunCopy.label)
                            .padding(.top, 8)
                            .accessibilityAddTraits(.isHeader)
                    }
                } else {
                    header
                }

                // The own run: the same Today an athlete sees.
                if showsOwnRun {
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
                    if let coachName = coachPresence.coachName {
                        AthleteBroadcastToday(coachName: coachName)
                    }

                    // Never leave Today blank while the coach builds the plan, and
                    // keep the retry here rather than behind a vanished banner.
                    if let planCard {
                        PlanGenerationStatusCard(card: planCard, coachName: coachPresence.coachName, onRetry: retryPlanGeneration)
                    }

                    if !weekWorkouts.isEmpty {
                        TodayWeekStripSection(workouts: weekWorkouts, weekRange: weekRangeLabel) { workout in
                            openWorkoutDetail(workout)
                        }
                        .runSmartStaggeredAppear(index: 0)
                    }

                    if !hasNoWorkout {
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

                    if !hasNoWorkout, let safety = recommendation.safetyExplanation {
                        SafetyExplanationCard(
                            explanation: safety,
                            onAction: { router.open(.amendWorkout(primaryWorkout)) }
                        )
                        .runSmartStaggeredAppear(index: 2)
                    }

                    if !hasNoWorkout, explanation.trigger != .normal || !explanation.isOnTrack {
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
                        if !hasNoWorkout {
                            Beginner5KHabitCard(track: habitTrack)
                                .runSmartStaggeredAppear(index: 8)
                        }
                    } else if let summary = weeklySummary {
                        WeeklyProgressCard(
                            summary: summary,
                            onTapCoach: openTodayCoach
                        )
                        .runSmartStaggeredAppear(index: 8)
                    }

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
            }
            .foregroundStyle(Color.textPrimary)
            .padding(.horizontal, RunSmartSpacing.md)
            .padding(.top, 18)
            .padding(.bottom, 140)
        }
        // P4.2: reloads when a coach's own run appears; nothing loads while it is hidden.
        .task(id: showsOwnRun) {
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
        // P4.2: a coach with no plan of their own sees only athletes here. Nothing to load.
        guard showsOwnRun else { return }
        newestLoad += 1
        let load = newestLoad
        if session.isOffline {
            // The full load below waits for its slowest request. Show the saved plan first.
            let rec = await services.todayRecommendation()
            let week = await services.weeklyPlan()
            let next = await services.nextWorkouts(limit: 3)
            let plan = await services.activeTrainingPlan()
            guard !Task.isCancelled, load == newestLoad else { return }
            recommendation = rec
            weekWorkouts = week
            nextWorkouts = next
            activePlan = plan
        }
        async let recommendationTask = services.todayRecommendation()
        async let weekTask = services.weeklyPlan()
        async let nextWorkoutsTask = services.nextWorkouts(limit: 3)
        // Enough to reach the training run's report past a few short test runs.
        async let reportsTask = services.latestRunReports(limit: 10)
        async let activePlanTask = services.activeTrainingPlan()
        async let runsTask = services.recentRuns().trainingRuns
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
        guard load == newestLoad else { return }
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
        // Every load: the service returns the saved card until this week's runs change.
        let summary = await services.generateWeeklySummary()
        // A cancelled load returns nil, and a newer one is already on its way.
        guard !Task.isCancelled, load == newestLoad else { return }
        weeklySummary = summary
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(RunnerName.greeting(greeting, name: session.onboardingProfile.displayName))
                    .font(.displayMD)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.72)
                    .accessibilityAddTraits(.isHeader)
                // The one-time card below asks first; after it is dismissed this link stays.
                if RunnerName.resolved(session.onboardingProfile.displayName) == nil, !showsNamePrompt {
                    Button("Add your name") { showNameSheet = true }
                        .font(.bodyMD.weight(.semibold))
                        .foregroundStyle(Color.accentPrimary)
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("today.addName")
                }
                if let meta = headerMetaLine {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if headerStreakDays != nil {
                            Image(systemName: "flame.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color.accentEnergy)
                                .accessibilityHidden(true)
                        }
                        Text(verbatim: meta)
                            .font(.bodySM)
                            .foregroundStyle(Color.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if session.isOffline { OfflineStatusLine() }
            }
            Spacer(minLength: 12)
            AICoachHeaderButton { router.openCoach(context: .today) }
        }
        .padding(.top, 4)
    }

    /// WP-44 S3: backends send "12 days", "12 day streak", or even "3x/week";
    /// only a parsed day count becomes the streak label.
    private var headerStreakDays: Int? {
        guard let days = TrainingMetrics.streakDays(fromLabel: recommendation.streak), days > 0 else { return nil }
        return days
    }

    /// Board meta line: "11 day streak · Dana's plan · Week 4 of 8". Parts that are unknown are left out.
    private var headerMetaLine: String? {
        var parts: [String] = []
        if let days = headerStreakDays {
            parts.append(TrainingMetrics.streakLabel(days: days))
        }
        if let coachName = coachPresence.coachName {
            parts.append(CoachPresenceCopy.groupTitleNoGoal(coachName))
        }
        if let plan = activePlan, plan.totalWeeks > 0 {
            let week = TrainingMetrics.currentWeekNumber(
                planStartDate: plan.startDate,
                totalWeeks: plan.totalWeeks,
                now: Date()
            )
            parts.append("Week \(week) of \(plan.totalWeeks)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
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
            router.showMyPlan()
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
        if let detail = SupabaseRunSmartServices.report(for: recentRuns.first, in: runReports)?.toDetail() {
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
                        .foregroundStyle(Color.onAccent)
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
                        .foregroundStyle(Color.onAccent)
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
                        .foregroundStyle(Color.textPrimary)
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
                            .foregroundStyle(Color.textPrimary)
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
        WeekDotStrip(days: WeekDotStrip.days(for: workouts), onDay: onWorkout)
            .accessibilityLabel("This week, \(weekRange)")
    }
}

private struct TodayWorkoutRecommendationCard: View {
    @Environment(\.coachAssistantActive) private var coachAssistantActive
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

    /// "TODAY · TEMPO RUN" on the board; other states keep their own headline.
    private var label: String {
        switch state.kind {
        case .plannedToday, .completedToday:
            return "Today · \(workout.kind.rawValue)"
        case .upNext:
            return "\(state.headline) · \(workout.kind.rawValue)"
        default:
            return state.headline
        }
    }

    private var coachBadgeName: String? {
        guard workout.coachLocked else { return nil }
        return coachName
    }

    /// The AI is "AI Coach" alone; next to a human coach it goes by the app name.
    private var aiName: String {
        coachAssistantActive ? RunSmartBrand.appName : "AI Coach"
    }

    var body: some View {
        HeroCard(accent: .accentPrimary, cornerRadius: RunSmartRadius.lg, padding: RunSmartSpacing.heroPadding) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: label.uppercased())
                        .font(.labelSM)
                        .tracking(1.7)
                        .foregroundStyle(Color.accentPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    if let coachBadgeName {
                        CoachSetBadge(coachName: coachBadgeName, workout: workout)
                    } else if state.showsStartAction, let duration = display.duration {
                        Text(verbatim: duration)
                            .font(.labelLG.weight(.regular))
                            .foregroundStyle(Color.textSecondary)
                    }
                }

                Text(display.title)
                    .font(.displayLG)
                    .tracking(-0.68)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(3)
                    .minimumScaleFactor(0.72)
                    .fixedSize(horizontal: false, vertical: true)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { chips }
                    VStack(alignment: .leading, spacing: 8) { chips }
                }

                if let rationale = recommendation.rationale, !rationale.isEmpty {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.accentPrimary)
                            .padding(.top, 2)
                            .accessibilityHidden(true)
                        (Text(verbatim: "\(aiName): ").bold().foregroundColor(Color.textPrimary)
                            + Text(rationale).foregroundColor(Color.textBody))
                            .font(.bodySM)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let guidance = state.restDayGuidance {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("HOW TO RECOVER")
                            .font(.labelSM)
                            .tracking(1.7)
                            .foregroundStyle(Color.textSecondary)
                        ForEach(guidance, id: \.self) { line in
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(Color.accentPrimary)
                                Text(line)
                                    .font(.bodySM)
                                    .foregroundStyle(Color.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.textPrimary.opacity(0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }

                if isExpanded {
                    VStack(spacing: 0) {
                        ForEach(display.steps) { step in
                            TodayWorkoutStepRow(step: step, isLast: step.id == display.steps.last?.id)
                        }
                        if display.steps.isEmpty {
                            Text("Coach details will appear once the workout structure is available.")
                                .font(.bodySM)
                                .foregroundStyle(Color.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                Button(action: primaryAction) {
                    Label(state.primaryActionTitle, systemImage: primaryActionSymbol)
                }
                .buttonStyle(HeroCTAButtonStyle())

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
                    HStack(spacing: 6) {
                        Text(isExpanded ? "Hide steps" : "Steps and details")
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.bold))
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                    .font(.bodySM.weight(.semibold))
                    .foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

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
                    .font(.labelLG)
                    .foregroundStyle(Color.textSecondary)
                    .frame(minHeight: 44)
                } else if let upNext = state.upNextWorkout, state.kind == .completedToday {
                    HStack(spacing: 8) {
                        Image(systemName: "calendar")
                            .font(.caption.weight(.bold))
                        Text("Up next: \(upNext.title)")
                            .lineLimit(2)
                            .minimumScaleFactor(0.74)
                    }
                    .font(.labelLG)
                    .foregroundStyle(Color.textSecondary)
                }
            }
        }
    }

    @ViewBuilder
    private var chips: some View {
        let texts = display.chips(fromCoach: coachBadgeName != nil)
        ForEach(texts, id: \.self) { text in
            StatusChip(text: text, tint: text == display.distance ? .accentPrimary : text == display.targetPace ? .accentEnergy : .accentRecovery)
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

private struct TodayWorkoutStepRow: View {
    var step: WorkoutStep
    var isLast = false

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(step.tint)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(step.title)
                .font(.bodyMD)
                .foregroundStyle(Color.textPrimary)
            Spacer(minLength: 8)
            Text("\(step.duration) · \(step.target)")
                .font(.bodyMD)
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) {
            if !isLast {
                Rectangle().fill(Color.border).frame(height: 1)
            }
        }
        .accessibilityElement(children: .combine)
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
            ContentCard(padding: 0) {
                HStack(spacing: 12) {
                    Image(systemName: "figure.run")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Color.onAccent)
                        .frame(width: 40, height: 40)
                        .background(Color.accentLime, in: Circle())
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("LAST RUN")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(1.5)
                            .foregroundStyle(Color.accentPrimary)
                        Text(report.displayTitle)
                            .font(.headingMD.weight(.bold))
                            .foregroundStyle(Color.textPrimary)
                            .lineLimit(2)
                        Text("\(report.dateLabel) · \(report.distance) · \(report.pace)")
                            .font(.labelLG.weight(.regular))
                            .foregroundStyle(Color.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 0)

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.textTertiary)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Latest run, \(report.displayTitle), \(report.dateLabel), \(report.distance), \(report.pace)")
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
                                Text(report.displayTitle)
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
                                    .foregroundStyle(Color.onAccent)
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
            title: displayTitle,
            dateLabel: dateLabel,
            source: source.isEmpty ? "CoachRunner" : RunSmartAttribution.displaySourceLabel(source),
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
                        .foregroundStyle(Color.onAccent)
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
                    .foregroundStyle(message.isUser ? Color.onAccent : Color.textPrimary)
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
            WorkoutTypeTile(kind: workout.kind)
            VStack(alignment: .leading, spacing: 3) {
                Text(workout.title)
                    .font(.bodyMD.weight(.semibold))
                    .foregroundStyle(Color.textPrimary)
                HStack(spacing: 6) {
                    Text(dateLabel)
                        .font(.labelSM)
                        .foregroundStyle(Color.textSecondary)
                    Text("·")
                        .foregroundStyle(Color.textTertiary)
                    Text(workout.distance)
                        .font(.labelSM)
                        .foregroundStyle(Color.textSecondary)
                    if let pace = StructuredWorkoutFactory.derivedPaceLabel(workout: workout) {
                        Text("·")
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
        VStack(alignment: .leading, spacing: 6) {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: RunSmartSpacing.gridGap), count: 3),
                spacing: RunSmartSpacing.gridGap
            ) {
                BoardStatTile(value: summary.stepsDisplay, label: "Steps")
                BoardStatTile(value: summary.caloriesDisplay, label: "Active kcal")
                BoardStatTile(value: summary.sleepDisplay, label: "Sleep")
            }
            // HealthKit-sourced metrics → attributed to Apple Health (conservative source policy).
            Text("From Apple Health")
                .font(.tabLabel)
                .foregroundStyle(Color.textTertiary)
                .padding(.leading, 4)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Today's activity from Apple Health. Steps \(summary.stepsDisplay), active calories \(summary.caloriesDisplay), sleep \(summary.sleepDisplay).")
    }
}
