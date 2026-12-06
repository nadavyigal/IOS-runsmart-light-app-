import SwiftUI

struct FlexWeekEntryView: View {
    @Environment(\.runSmartServices) private var services
    @EnvironmentObject private var router: AppRouter

    var launch: FlexWeekLaunchContext
    var onDismiss: () -> Void

    @State private var currentWeek: [PlannedWorkout] = []
    @State private var readinessContext: ReadinessContext?
    @State private var isLoading = true
    @State private var loadFailed = false

    var body: some View {
        Group {
            if isLoading {
                loadingShell
            } else if loadFailed || currentWeek.isEmpty {
                unavailableShell
            } else {
                FlexWeekFlowView(
                    currentWeek: currentWeek,
                    readinessContext: readinessContext,
                    preselectedReason: launch.preselectedReason,
                    entryPoint: launch.entryPoint,
                    onDismiss: onDismiss,
                    onTalkToCoach: {
                        onDismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            router.openCoach(context: "flex_week_intervention")
                        }
                    }
                )
            }
        }
        .task(id: launch.id) {
            await load()
        }
    }

    private var loadingShell: some View {
        ZStack {
            RunSmartBackground(context: .plan)
                .ignoresSafeArea()

            RunSmartPanel(cornerRadius: 22, padding: 20, accent: .accentPrimary) {
                VStack(alignment: .leading, spacing: 14) {
                    SectionLabel(title: "Flex Week")
                    Text("Loading your week…")
                        .font(.headingMD.weight(.bold))
                    ProgressView()
                        .tint(.accentPrimary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 20)
        }
    }

    private var unavailableShell: some View {
        ZStack {
            RunSmartBackground(context: .plan)
                .ignoresSafeArea()

            VStack(spacing: 18) {
                Text("No plan week to adjust")
                    .font(.headingMD.weight(.bold))
                Text("Create or sync a training plan first, then come back to flex the week.")
                    .font(.bodyMD)
                    .foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)

                Button("Close", action: onDismiss)
                    .buttonStyle(NeonButtonStyle())
                    .padding(.horizontal, 20)
            }
            .foregroundStyle(Color.textPrimary)
        }
    }

    private func load() async {
        isLoading = true
        loadFailed = false

        async let weekTask = services.weeklyPlan()
        async let todayTask = services.todayRecommendation()
        async let recoveryTask = services.recoverySnapshot()
        // 120-day history, not the 14-day list: missing weeks must not read as rest.
        async let historyTask = TrainingAnalyticsHistory.load(from: services)
        let (week, today, recovery, history) = await (weekTask, todayTask, recoveryTask, historyTask)

        currentWeek = week
        readinessContext = ReadinessContext.make(
            recovery: recovery,
            recommendation: today,
            load: history.loadMetrics()
        )
        loadFailed = week.isEmpty
        isLoading = false
    }
}

struct FlexWeekAdjustPill: View {
    @Environment(\.coachAssistantActive) private var coachAssistantActive
    var onTap: () -> Void

    /// "AI Coach" alone; next to a human coach the AI goes by the app name.
    private var aiName: String {
        coachAssistantActive ? RunSmartBrand.appName : "AI Coach"
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.accentPrimary)
                    .frame(width: 40, height: 40)
                    .background(Color.accentPrimarySoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Life got in the way?")
                        .font(.headingMD.weight(.bold))
                        .foregroundStyle(Color.textPrimary)
                    Text("\(aiName) rewrites the rest of this week.")
                        .font(.labelLG.weight(.regular))
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)

                Text("Flex week")
                    .font(.bodySM.weight(.heavy))
                    .foregroundStyle(Color.onAccent)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.accentPrimary, in: Capsule())
                    .fixedSize()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(Color.surfaceCard, in: RoundedRectangle(cornerRadius: RunSmartRadius.md, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: RunSmartRadius.md, style: .continuous)
                    .stroke(Color.border, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Life got in the way? Open Flex week")
    }
}

struct FlexWeekTodayLink: View {
    var onTap: () -> Void

    var body: some View {
        NudgeRow(text: "Not feeling 100%? Reshape the rest of this week.", actionTitle: "Adjust", action: onTap) {
            Image(systemName: "calendar")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.accentPrimary)
                .accessibilityHidden(true)
        }
        .accessibilityLabel("Not feeling 100 percent? Adjust your week")
    }
}

#if DEBUG
#Preview("Flex Week Entry") {
    FlexWeekEntryView(
        launch: FlexWeekLaunchContext(entryPoint: .planPill),
        onDismiss: {}
    )
    .environment(\.runSmartServices, MockRunSmartServices())
    .preferredColorScheme(.light)
}
#endif
