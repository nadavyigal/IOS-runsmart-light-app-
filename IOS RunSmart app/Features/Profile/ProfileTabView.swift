import SwiftUI

struct ProfileTabView: View {
    @Environment(\.runSmartServices) private var services
    @Environment(\.coachAssistantActive) private var coachAssistantActive
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var session: SupabaseSession
    /// P4.2: coaches get the Coaching section (the plan-setup question moved here).
    @EnvironmentObject private var coachMode: CoachModeStore

    @State private var runner = RunnerProfile(name: "", goal: "Loading", streak: "--", level: "--", totalRuns: 0, totalDistance: 0, totalTime: "0h 0m")
    @State private var achievements: [Achievement] = []
    @State private var workoutExport = HealthKitSyncService.WorkoutExport.current
    @State private var deviceStatuses: [ConnectedDeviceStatus] = []
    @State private var recentRuns: [RecordedRun] = []
    @State private var optimization: ProfileOptimizationSummary = .loading
    @State private var challenge: ChallengeSummary = .loading
    @State private var navPath: [SecondaryDestination] = []
    @State private var showStravaSheet = false
    @ObservedObject private var strava = StravaConnectionService.shared

    var body: some View {
        NavigationStack(path: $navPath) {
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 14) {
                    RunSmartTopBar(title: "Profile", showSettings: true) {
                        open(.account)
                    }

                    identityHeader
                    statsBar
                    if RunSmartFeatures.coachModeEnabled, coachMode.isCoach {
                        CoachingSetupSection()
                    }
                    connectedSection
                    trainingDataCard
                    coachSettingsGrid
                    coachSparkCard
                    optimizationCards
                    achievementsGallery
                }
                .foregroundStyle(Color.textPrimary)
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 140)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: SecondaryDestination.self) { destination in
                SecondaryFlowView(destination: destination)
            }
        }
        .onChange(of: navPath.count) { _, _ in workoutExport = .current }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            workoutExport = .current
        }
        .sheet(isPresented: $showStravaSheet) {
            StravaConnectionView()
        }
        .task {
            await loadProfileData()
        }
        .onReceive(NotificationCenter.default.publisher(for: .runSmartRunsDidChange)) { _ in
            refreshProfileData()
        }
        .onReceive(NotificationCenter.default.publisher(for: .runSmartReportsDidChange)) { _ in
            refreshProfileData()
        }
        .onReceive(NotificationCenter.default.publisher(for: .runSmartPlanDidChange)) { _ in
            refreshProfileData()
        }
    }

    private func loadProfileData() async {
        async let runnerTask = services.runnerProfile()
        async let achievementsTask = services.achievements()
        async let statusesTask = services.deviceStatuses()
        async let runsTask = services.recentRuns()
        async let challengeTask = services.activeChallenge()
        async let historyTask = TrainingAnalyticsHistory.load(from: services)
        let history: TrainingAnalyticsHistory
        (runner, achievements, deviceStatuses, recentRuns, challenge, history) = await (
            runnerTask,
            achievementsTask,
            statusesTask,
            runsTask,
            challengeTask,
            historyTask
        )
        // 120-day history: best 5 km (90 days), 8 weeks of consistency, base load.
        optimization = history.optimizationSummary(goal: runner.goal)
    }

    private func refreshProfileData() {
        Task { await loadProfileData() }
    }

    private func open(_ destination: SecondaryDestination) {
        navPath.append(destination)
    }

    private func openProfileCoach() {
        router.openCoach(context: .profile)
    }

    private var identityHeader: some View {
        HStack(spacing: 18) {
            CoachAvatar(size: 118, showBolt: true)
                VStack(alignment: .leading, spacing: 6) {
                    // The session name updates the moment the runner saves one; the loaded profile can lag.
                    Text(RunnerName.resolved(session.onboardingProfile.displayName) ?? RunnerName.label(runner.name))
                        .font(.displayMD)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    HStack(spacing: 7) {
                        Text(runner.goal)
                        // No streak yet → no separator dot either, so a new
                        // runner doesn't get a dangling bullet.
                        if let streakDisplay {
                            Circle()
                                .fill(Color.accentPrimary)
                                .frame(width: 6, height: 6)
                            Text(streakDisplay)
                        }
                    }
                    .font(.bodyLG.weight(.medium))
                        .foregroundStyle(Color.textSecondary)
                }
                Spacer()
        }
    }

    /// Counted numbers only. "Level 14" was the same for everybody.
    static func stats(for runner: RunnerProfile) -> [(title: String, value: String, detail: String)] {
        [
            ("Total Runs", "\(runner.totalRuns)", ""),
            ("Total Distance", "\(runner.totalDistance)", "km"),
            ("Total Time", runner.totalTime, "")
        ]
    }

    private var statsBar: some View {
        RunSmartPanel(cornerRadius: 18, padding: 0) {
            HStack(spacing: 0) {
                ForEach(Array(Self.stats(for: runner).enumerated()), id: \.offset) { index, stat in
                    if index > 0 { Divider().background(Color.border) }
                    ProfileStat(title: stat.title, value: stat.value, detail: stat.detail)
                }
            }
            .padding(.vertical, 14)
        }
    }

    private var coachSparkCard: some View {
        RunSmartPanel(cornerRadius: 22, padding: 18, accent: .accentPrimary) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: CoachAssistantCopy.apply("Your AI Coach", assistant: coachAssistantActive))
                    HStack(spacing: 8) {
                        Text("Coach Spark")
                            .font(.displayMD)
                            .lineLimit(1)
                            .minimumScaleFactor(0.76)
                        StatusChip(text: "AI", tint: .accentPrimary)
                    }
                    Text("Adaptive. Motivating. Data-driven.")
                        .font(.bodyLG)
                        .foregroundStyle(Color.textSecondary)
                    Text("I use your recent training to give personal coaching before and after runs, with adaptive plan guidance you control.")
                        .font(.bodyMD)
                        .foregroundStyle(Color.textSecondary)
                        .lineLimit(3)

                    Button(action: openProfileCoach) {
                        Label("Chat with Coach", systemImage: "text.bubble")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.accentPrimary)
                            .padding(.horizontal, 14)
                            .frame(height: 42)
                            .background(Color.accentPrimary.opacity(0.08), in: Capsule())
                            .overlay(Capsule().stroke(Color.accentPrimary.opacity(0.55), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 0)

                ZStack {
                    Circle()
                        .stroke(Color.accentPrimary.opacity(0.42), lineWidth: 3)
                        .frame(width: 122, height: 122)
                        .shadow(color: Color.accentPrimary.opacity(0.45), radius: 24)
                    RunSmartLogoMark(size: 82, filled: false)
                }
                .frame(width: 128)
            }
        }
    }

    private var coachSettingsGrid: some View {
        RunSmartPanel(cornerRadius: 20, padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(title: "Coach Settings")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ProfileActionTile(title: "Run Reminders", value: session.onboardingProfile.notificationsEnabled ? "On" : "Off", symbol: "bell.badge.fill") {
                        open(.reminders)
                    }
                    ProfileActionTile(title: "Coaching Tone", value: CoachingTone.displayLabel(for: session.onboardingProfile.coachingTone), symbol: "waveform") {
                        open(.coachingTone)
                    }
                    ProfileActionTile(title: "Goal & Plan", value: session.onboardingProfile.goal.isEmpty ? "Not set" : session.onboardingProfile.goal, symbol: "target") {
                        open(.goalWizard)
                    }
                    ProfileActionTile(title: "Challenges", value: challenge.isActive ? challenge.dayLabel : "Adopt", symbol: "trophy.fill") {
                        open(.challenges)
                    }
                    ProfileActionTile(title: "Training Data", value: weeklyDistanceLabel, symbol: "figure.run") {
                        open(.trainingData)
                    }
                    ProfileActionTile(title: "Check-in Cadence", value: "Every 3 Days", symbol: "calendar") {
                        open(.reminders)
                    }
                }
            }
        }
    }

    private var trainingDataCard: some View {
        let profile = session.onboardingProfile
        let estimated = TrainingDataBaseline.averageWeeklyDistanceKm(from: recentRuns.trainingRuns)
        let saved = profile.averageWeeklyDistanceKm
        let value = saved ?? estimated
        let source = saved != nil
            ? (profile.trainingDataSource?.displayName ?? "Manual")
            : estimatedTrainingDataSourceLabel

        return RunSmartPanel(cornerRadius: 20, padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionLabel(title: "Training Data")
                    Spacer()
                    Button { open(.trainingData) } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.bodyMD.weight(.bold))
                            .foregroundStyle(Color.accentPrimary)
                            .frame(width: 34, height: 34)
                            .background(Color.accentPrimary.opacity(0.10), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit training data")
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    TrainingDataMetricTile(
                        title: "Experience",
                        value: profile.experience.isEmpty ? "Not set" : profile.experience.capitalized,
                        detail: "Plan progression",
                        symbol: "figure.run",
                        tint: .accentPrimary
                    )
                    TrainingDataMetricTile(
                        title: "Weekly Distance",
                        value: value.map { String(format: "%.1f", $0) } ?? "--",
                        detail: value == nil ? "Needed" : "km / week",
                        symbol: "point.topleft.down.curvedto.point.bottomright.up",
                        tint: .accentRecovery
                    )
                    TrainingDataMetricTile(
                        title: "Age",
                        value: ageLabel,
                        detail: profile.age == nil ? "Needed" : "years",
                        symbol: "person.crop.circle.fill",
                        tint: .accentHeart
                    )
                }

                ConnectedServiceTile(
                    title: source,
                    detail: saved == nil && estimated != nil ? "Review and save estimate" : "Saved training baseline",
                    status: saved == nil && estimated != nil ? "Estimate" : (saved == nil ? "Missing" : "Saved"),
                    symbol: source.lowercased().contains("garmin") ? "link.circle.fill" : "checkmark.seal.fill",
                    tint: saved == nil ? .accentRecovery : .accentPrimary
                ) {
                    open(.trainingData)
                }
            }
        }
    }

    private var optimizationCards: some View {
        RunSmartPanel(cornerRadius: 20, padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(title: "Coach Optimizing For")
                HStack(spacing: 10) {
                    // Real values only (Stage 4): best 5 km, active weeks, base load.
                    ProfileOptimizationTile(tile: optimization.goal, symbol: "chart.line.uptrend.xyaxis", tint: .accentPrimary)
                    ProfileOptimizationTile(tile: optimization.consistency, symbol: "chart.bar.fill", tint: .accentSuccess)
                    ProfileOptimizationTile(tile: optimization.base, symbol: "waveform.path.ecg", tint: .accentPrimary)
                }
            }
        }
    }

    private var achievementsGallery: some View {
        RunSmartPanel(cornerRadius: 20, padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionLabel(title: "Achievements")
                    Button { open(.badgeCabinet) } label: {
                        Text("View all")
                            .font(.labelSM)
                            .tracking(1.1)
                            .foregroundStyle(Color.accentPrimary)
                    }
                    .buttonStyle(.plain)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(achievements) { achievement in
                            AchievementBadge(achievement: achievement)
                        }
                    }
                }
                if let achievement = achievements.first {
                    ProgressShareButton(payload: .milestone(
                        title: achievement.title,
                        subtitle: achievement.subtitle,
                        value: streakDisplay,
                        insight: "A private CoachRunner milestone worth keeping."
                    ))
                }
            }
        }
    }

    private var connectedSection: some View {
        RunSmartPanel(cornerRadius: 20, padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(title: "Connected")
                VStack(spacing: 8) {
                    ConnectedServiceTile(title: "Garmin", detail: "Garmin Connect", status: statusLabel("Garmin Connect"), symbol: "link.circle.fill", tint: .accentPrimary, brandImageName: "GarminConnectTile") {
                        open(.connectedService("Garmin Connect"))
                    }
                    ConnectedServiceTile(
                        title: "Wellness Trends",
                        detail: isGarminConnected ? "Body Battery & insights" : "Connect Garmin to view insights",
                        status: isGarminConnected ? "View" : "Connect",
                        symbol: "waveform.path.ecg",
                        tint: .accentRecovery,
                        showsStatusDot: false,
                        statusTint: isGarminConnected ? .accentPrimary : .accentEnergy
                    ) {
                        open(.wellnessTrends)
                    }
                    ConnectedServiceTile(title: "HealthKit", detail: workoutExport.rawValue, status: statusLabel("HealthKit"), symbol: "heart.fill", tint: .accentHeart) {
                        open(.connectedService("HealthKit"))
                    }
                    stravaTile
                    ConnectedServiceTile(title: "Prefs", detail: "Reminders", status: session.onboardingProfile.notificationsEnabled ? "On" : "Manage", symbol: "bell.fill", tint: .accentRecovery) {
                        open(.reminders)
                    }
                    ConnectedServiceTile(title: "Account", detail: "Privacy", status: "Manage", symbol: "lock.shield.fill", tint: .textSecondary) {
                        open(.account)
                    }
                }
            }
        }
    }

    /// Hidden entirely when the build has no Strava client id.
    @ViewBuilder
    private var stravaTile: some View {
        switch strava.availability(isSignedIn: session.isAuthenticated) {
        case .hidden:
            EmptyView()
        case .signInRequired:
            ConnectedServiceTile(title: "Strava", detail: "Sign in to connect Strava", status: "Sign in", symbol: "figure.run.circle.fill", tint: .accentEnergy, showsStatusDot: false) {
                showStravaSheet = true
            }
        case .available:
            ConnectedServiceTile(
                title: "Strava",
                detail: strava.connectedAthleteName.map { "Connected as \($0)" } ?? "Send runs to Strava",
                status: strava.isConnected ? "Connected" : "Connect",
                symbol: "figure.run.circle.fill",
                tint: .accentEnergy,
                showsStatusDot: strava.isConnected
            ) {
                showStravaSheet = true
            }
        }
    }

    private func statusLabel(_ provider: String) -> String {
        deviceStatuses.first(where: { $0.provider == provider })?.state.rawValue.capitalized ?? "Disconnected"
    }

    private var isGarminConnected: Bool {
        deviceStatuses.first(where: { $0.provider == "Garmin Connect" })?.state == .connected
    }

    private var estimatedTrainingDataSourceLabel: String {
        guard TrainingDataBaseline.averageWeeklyDistanceKm(from: recentRuns.trainingRuns) != nil else { return "Manual setup needed" }
        return TrainingDataBaseline.inferredSource(from: recentRuns)?.displayName ?? "Recent runs"
    }

    // WP-44 S3: render streaks through the single accessor so Profile can never
    // disagree with Today about the unit ("11-week" vs "11 day") — or about
    // whether there is a streak at all. nil means "show nothing": a brand-new
    // runner's backend label is "0 day streak", and the old `?? runner.streak`
    // fallback re-rendered that raw value here while Today correctly hid it.
    private var streakDisplay: String? {
        TrainingMetrics.canonicalStreakLabel(fromLabel: runner.streak)
    }

    private var weeklyDistanceLabel: String {
        let value = session.onboardingProfile.averageWeeklyDistanceKm
            ?? TrainingDataBaseline.averageWeeklyDistanceKm(from: recentRuns.trainingRuns)
        return value.map { String(format: "%.0f km/wk", $0) } ?? "Set baseline"
    }

    private var ageLabel: String {
        session.onboardingProfile.age.map(String.init) ?? "--"
    }
}

private struct TrainingDataMetricTile: View {
    var title: String
    var value: String
    var detail: String
    var symbol: String
    var tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: symbol)
                    .foregroundStyle(tint)
                Spacer()
            }
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.textSecondary)
                .lineLimit(1)
            Text(value)
                .font(.bodyMD.weight(.bold))
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.68)
            Text(detail)
                .font(.caption2)
                .foregroundStyle(Color.textTertiary)
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
        .background(Color.surfaceCard.opacity(0.78), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.border, lineWidth: 1))
    }
}

struct ProfileStat: View {
    var title: String
    var value: String
    var detail: String

    var body: some View {
        VStack(spacing: 4) {
            Text(title.uppercased())
                .font(.labelSM)
                .tracking(1.1)
                .foregroundStyle(Color.textSecondary)
            Text(value)
                .font(.metricSM)
                .monospacedDigit()
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.62)
            Text(detail.isEmpty ? " " : detail)
                .font(.caption2)
                .foregroundStyle(Color.textTertiary)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct ProfileActionTile: View {
    var title: String
    var value: String
    var symbol: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: symbol)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.accentPrimary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                        .foregroundStyle(Color.textSecondary)
                }
                Spacer(minLength: 0)
                Text(title)
                    .font(.bodyMD)
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(2)
                Text(value)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.accentPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(12)
            .frame(minHeight: 110, alignment: .topLeading)
            .background(Color.surfaceCard.opacity(0.78), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

private struct ProfileOptimizationTile: View {
    var tile: ProfileOptimizationSummary.Tile
    var symbol: String
    var tint: Color

    private var title: String { tile.title }
    private var value: String { tile.value }
    private var detail: String { tile.detail }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(height: 28)
            if let values = tile.sparkline {
                RunSmartSparkline(values: values, tint: tint)
                    .frame(height: 28)
            } else {
                Color.clear.frame(height: 28)
            }
            Text(value)
                .font(.bodyMD.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.68)
            Text(detail)
                .font(.caption2)
                .foregroundStyle(Color.textSecondary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 126, alignment: .topLeading)
        .background(Color.surfaceCard.opacity(0.78), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.border, lineWidth: 1))
    }
}

struct ConnectedServiceTile: View {
    var title: String
    var detail: String
    var status: String
    var symbol: String
    var tint: Color
    var brandImageName: String? = nil
    var showsStatusDot = true
    var statusTint: Color? = nil
    var action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    /// At accessibility sizes the status moves under the detail and the text wraps,
    /// so "Garmin" and "Disconnected" are never cut to "Gar…" (release hand test 2026-12-04).
    private var isLargeType: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Group {
                    if let brandImageName {
                        // Brand guidelines prohibit altering official marks (no reshaping/cropping) --
                        // render the tile at its native shape, unlike the app's own iconography below.
                        Image(brandImageName)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 34, height: 34)
                    } else {
                        Image(systemName: symbol)
                            .font(.bodyMD.weight(.bold))
                            .foregroundStyle(tint)
                            .frame(width: 34, height: 34)
                            .background(tint.opacity(0.12), in: Circle())
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.bodyMD.weight(.semibold))
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(isLargeType ? nil : 1)
                        .minimumScaleFactor(0.72)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Color.textSecondary)
                        .lineLimit(isLargeType ? nil : 1)
                    if isLargeType { statusLabel }
                }
                .fixedSize(horizontal: false, vertical: isLargeType)
                Spacer(minLength: 4)
                if !isLargeType { statusLabel }
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(Color.textSecondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, isLargeType ? 10 : 0)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Color.surfaceCard.opacity(0.78), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var statusLabel: some View {
        HStack(spacing: 6) {
            if showsStatusDot {
                Circle()
                    .fill(resolvedStatusTint)
                    .frame(width: 7, height: 7)
            }
            Text(status)
                .font(.caption.weight(.semibold))
                .foregroundStyle(resolvedStatusTint)
                .lineLimit(isLargeType ? nil : 1)
                .minimumScaleFactor(isLargeType ? 1 : 0.72)
                .fixedSize(horizontal: false, vertical: isLargeType)
        }
    }

    private var resolvedStatusTint: Color {
        if let statusTint { return statusTint }
        let lowered = status.lowercased()
        // "Disconnected" contains "connected", so rule it out first.
        if lowered.contains("disconnect") || lowered.contains("not connected") { return .textSecondary }
        return lowered.contains("connected") || status == "On" ? .accentPrimary : .textSecondary
    }
}

struct AchievementBadge: View {
    var achievement: Achievement

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: achievement.symbol)
                .font(.title2.bold())
                .foregroundStyle(achievement.tint)
                .frame(width: 58, height: 58)
                .background(achievement.tint.opacity(0.12), in: Circle())
                .overlay(Circle().stroke(achievement.tint.opacity(0.78), lineWidth: 2))
            Text(achievement.title)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
            Text(achievement.subtitle)
                .font(.caption2)
                .foregroundStyle(Color.textTertiary)
        }
        .frame(width: 78)
    }
}

struct RecentActivityRow: View {
    var activity: DBGarminActivity
    var fallbackGarminDeviceName: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title3.bold())
                .foregroundStyle(Color.accentPrimary)
                .frame(width: 38, height: 38)
                .background(Color.accentPrimary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(activity.sportLabel)
                    .font(.subheadline.weight(.semibold))
                Text(metadataLine)
                    .font(.caption)
                    .foregroundStyle(Color.textSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(activity.distanceKmLabel)
                    .font(.subheadline.weight(.semibold))
                Text(activity.durationLabel)
                    .font(.caption)
                    .foregroundStyle(Color.textSecondary)
            }
        }
        .padding(10)
        .background(Color.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var symbol: String {
        let s = (activity.sport ?? "").lowercased()
        if s.contains("run") { return "figure.run" }
        if s.contains("walk") { return "figure.walk" }
        if s.contains("bike") || s.contains("cycle") { return "bicycle" }
        if s.contains("swim") { return "figure.pool.swim" }
        return "figure.mixed.cardio"
    }

    private var metadataLine: String {
        let attribution = RunSmartAttribution.garminDeviceLabel(
            deviceName: activity.deviceName,
            fallbackGarminDeviceName: fallbackGarminDeviceName
        )
        return "\(activity.relativeStartLabel) · \(attribution)"
    }
}
