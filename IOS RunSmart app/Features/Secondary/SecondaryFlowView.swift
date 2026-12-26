import CoreLocation
import ActivityKit
import SwiftUI

enum SecondaryDestination: Hashable, Identifiable {
    case workoutDetail(WorkoutSummary)
    case planAdjustment
    case reschedule(WorkoutSummary)
    case amendWorkout(WorkoutSummary)
    case addActivity
    case routeSelector
    case runReport(DBGarminActivity)
    case runReportDetail(RunReportDetail, run: RecordedRun? = nil)
    case postRunSummary(RecordedRun?)
    case audioCues
    case lapMarker
    case voiceCoaching
    case coachingTone
    case trainingData
    case goalFocus
    case reminders
    case connectedService(String)
    case challenges
    case recoveryDashboard
    case morningCheckin
    case goalWizard
    case weeklyRecap
    case wellnessTrends
    case zoneAnalysis
    case trainingLoad
    case routeCreator
    case badgeCabinet
    case shareRun(RecordedRun?)
    case routeDetail(SavedRoute)
    case joinCoach
    case myCoach
    case account

    var requiresCoachMode: Bool { self == .joinCoach || self == .myCoach }

    var id: String {
        switch self {
        case .workoutDetail(let w): "workoutDetail-\(w.id)"
        case .planAdjustment: "planAdjustment"
        case .reschedule(let w): "reschedule-\(w.id)"
        case .amendWorkout(let w): "amendWorkout-\(w.id)"
        case .addActivity: "addActivity"
        case .routeSelector: "routeSelector"
        case .runReport(let activity): "runReport-\(activity.id)"
        case .runReportDetail(let report, _): "runReportDetail-\(report.id)"
        case .postRunSummary(let run): "postRunSummary-\(run?.id.uuidString ?? "nil")"
        case .audioCues: "audioCues"
        case .lapMarker: "lapMarker"
        case .voiceCoaching: "voiceCoaching"
        case .coachingTone: "coachingTone"
        case .trainingData: "trainingData"
        case .goalFocus: "goalFocus"
        case .reminders: "reminders"
        case .connectedService(let name): "connectedService-\(name)"
        case .challenges: "challenges"
        case .recoveryDashboard: "recoveryDashboard"
        case .morningCheckin: "morningCheckin"
        case .goalWizard: "goalWizard"
        case .weeklyRecap: "weeklyRecap"
        case .wellnessTrends: "wellnessTrends"
        case .zoneAnalysis: "zoneAnalysis"
        case .trainingLoad: "trainingLoad"
        case .routeCreator: "routeCreator"
        case .badgeCabinet: "badgeCabinet"
        case .shareRun(let run): "shareRun-\(run?.id.uuidString ?? "nil")"
        case .routeDetail(let route): "routeDetail-\(route.id)"
        case .joinCoach: "joinCoach"
        case .myCoach: "myCoach"
        case .account: "account"
        }
    }

    var title: String {
        switch self {
        case .workoutDetail(let w): w.title
        case .planAdjustment: "Plan Adjustment"
        case .reschedule: "Reschedule"
        case .amendWorkout: "Amend Workout"
        case .addActivity: "Add"
        case .routeSelector: "Route Selector"
        case .runReport, .runReportDetail: "Run Report"
        case .postRunSummary: "Post-Run Summary"
        case .audioCues: "Audio Cues"
        case .lapMarker: "Lap Marker"
        case .voiceCoaching: "Voice Coaching"
        case .coachingTone: "Coaching Tone"
        case .trainingData: "Training Data"
        case .goalFocus: "Goal Focus"
        case .reminders: "Reminders & Preferences"
        case .connectedService(let name): name
        case .challenges: "Challenges"
        case .recoveryDashboard: "Recovery"
        case .morningCheckin: "Morning Check-In"
        case .goalWizard: "Goal Wizard"
        case .weeklyRecap: "Weekly Recap"
        case .wellnessTrends: "Wellness Trends"
        case .zoneAnalysis: "Zone Analysis"
        case .trainingLoad: "Training Load"
        case .routeCreator: "Route Creator"
        case .badgeCabinet: "Badge Cabinet"
        case .shareRun: "Share Run"
        case .routeDetail(let route): route.name
        case .joinCoach: "Join a coach"
        case .myCoach: "My coach"
        case .account: "Account"
        }
    }

    var subtitle: String {
        switch self {
        case .workoutDetail:
            "Session plan, purpose, and execution cues."
        case .planAdjustment:
            "Coach logic for safe plan changes."
        case .reschedule:
            "Move a workout without spiking weekly load."
        case .amendWorkout:
            "Adjust the workout details in your active plan."
        case .addActivity:
            "Log a run or plan a workout."
        case .routeSelector:
            "Choose a route that fits today's workout."
        case .runReport, .runReportDetail:
            "Review a saved run from your history."
        case .postRunSummary:
            "Review effort and save the completed run."
        case .audioCues:
            "Tune voice prompts, timing, and coaching moments."
        case .lapMarker:
            "Capture a split and annotate the effort."
        case .voiceCoaching:
            "Manage reminder and cue preferences for planned training."
        case .coachingTone:
            "Pick the coach personality for future guidance."
        case .trainingData:
            "Save the baseline your coach uses to size training load."
        case .goalFocus:
            "Tell the coach what to optimize this block around."
        case .reminders:
            "Schedule nudges, check-ins, and recovery prompts."
        case .connectedService:
            "Inspect sync status, permissions, and controls."
        case .challenges:
            "Adopt a challenge and track your progress."
        case .recoveryDashboard:
            "Readiness, sleep, HRV, and recovery signals."
        case .morningCheckin:
            "Capture how the runner feels before training."
        case .goalWizard:
            "Set or revise the training goal."
        case .weeklyRecap:
            "Summarize the week and next coaching move."
        case .wellnessTrends:
            "Body Battery, HRV, and recovery trends from your connected device."
        case .zoneAnalysis:
            "Understand effort distribution and heart rate zones."
        case .trainingLoad:
            "How hard your last four weeks have been, against what is optimal for you."
        case .routeCreator:
            "Build a route that matches the workout."
        case .badgeCabinet:
            "Browse earned and locked achievements."
        case .shareRun:
            "Prepare a polished run share card."
        case .routeDetail:
            "Route details, benchmark stats, and actions."
        case .joinCoach:
            "Enter your coach's code."
        case .myCoach:
            "Your coach, what they can see, and leaving."
        case .account:
            "Manage your sign-in and profile data."
        }
    }

    var symbol: String {
        switch self {
        case .workoutDetail(let workout): workout.kind.symbol
        case .planAdjustment: "slider.horizontal.3"
        case .reschedule: "calendar.badge.clock"
        case .amendWorkout: "slider.horizontal.3"
        case .addActivity: "plus.circle.fill"
        case .routeSelector: "map.fill"
        case .runReport, .runReportDetail: "chart.xyaxis.line"
        case .postRunSummary: "checkmark.seal.fill"
        case .audioCues: "speaker.wave.2.fill"
        case .lapMarker: "flag.fill"
        case .voiceCoaching: "waveform"
        case .coachingTone: "sparkles"
        case .trainingData: "figure.run"
        case .goalFocus: "target"
        case .reminders: "bell.badge.fill"
        case .connectedService: "link.circle.fill"
        case .challenges: "trophy.fill"
        case .recoveryDashboard: "heart.text.square.fill"
        case .morningCheckin: "sunrise.fill"
        case .goalWizard: "target"
        case .weeklyRecap: "calendar.badge.checkmark"
        case .wellnessTrends: "waveform.path.ecg"
        case .zoneAnalysis: "heart.circle.fill"
        case .trainingLoad: "chart.line.uptrend.xyaxis"
        case .routeCreator: "point.topleft.down.curvedto.point.bottomright.up"
        case .badgeCabinet: "seal.fill"
        case .shareRun: "square.and.arrow.up"
        case .routeDetail: "map.fill"
        case .joinCoach: "person.2.fill"
        case .myCoach: "person.crop.circle"
        case .account: "person.crop.circle.fill"
        }
    }
}

extension SecondaryDestination {
    /// Screens whose board header replaces the generic flow header.
    var drawsOwnHeader: Bool {
        if case .workoutDetail = self { return true }
        return false
    }
}

struct SecondaryFlowView: View {
    var destination: SecondaryDestination

    var body: some View {
        ZStack {
            RunSmartBackground()
            SecondaryContentView(destination: destination)
        }
        .preferredColorScheme(.light)
    }
}

private struct SecondaryContentView: View {
    @Environment(\.runSmartServices) private var services
    @EnvironmentObject private var session: SupabaseSession
    @EnvironmentObject private var coachLinks: CoachLinkStore
    var destination: SecondaryDestination

    private var lockCoachName: String { CoachLockCopy.coachName(coachLinks.currentLink) }

    var body: some View {
        if destination == .goalWizard {
            GoalWizardView()
        } else if destination.requiresCoachMode && !RunSmartFeatures.coachModeEnabled {
            EmptyView()
        } else if destination == .joinCoach {
            JoinCoachView()
                .id(session.currentUserID)
        } else if destination == .addActivity {
            AddActivityRoute(services: services)
        } else if destination == .myCoach {
            ScrollView {
                MyCoachView()
                    .id(session.currentUserID)
                    .padding(20)
            }
        } else {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: RunSmartSpacing.md) {
                    if !destination.drawsOwnHeader {
                        FlowHeader(destination: destination)
                    }
                    content
                    Spacer(minLength: 20)
                }
                .foregroundStyle(Color.textPrimary)
                .padding(20)
                .padding(.bottom, destination == .trainingData ? 120 : 0)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch destination {
        case .workoutDetail(let workout):
            WorkoutDetailScaffold(workout: workout)
        case .planAdjustment:
            PlanAdjustmentScaffold()
        case .reschedule(let workout):
            // C8.5 AC 5: a coach-set row never opens an editor, whichever button led here.
            if workout.coachLocked {
                CoachLockedWorkoutNotice(workout: workout, coachName: lockCoachName)
            } else {
                RescheduleScaffold(workout: workout)
            }
        case .amendWorkout(let workout):
            if workout.coachLocked {
                CoachLockedWorkoutNotice(workout: workout, coachName: lockCoachName)
            } else {
                AmendWorkoutScaffold(workout: workout)
            }
        case .addActivity:
            EmptyView()
        case .routeSelector:
            RouteSelectorScaffold()
        case .runReport(let activity):
            RunReportScaffold(activity: activity)
        case .runReportDetail(let report, let run):
            RunReportDetailScaffold(report: report, run: run)
        case .postRunSummary(let run):
            PostRunSummaryScaffold(run: run)
        case .audioCues:
            AudioCuesScaffold()
        case .lapMarker:
            LapMarkerScaffold()
        case .voiceCoaching:
            VoiceCoachingScaffold()
        case .coachingTone:
            CoachingToneScaffold()
        case .trainingData:
            TrainingDataEditor()
        case .goalFocus:
            GoalFocusEditor()
        case .reminders:
            ReminderPreferencesScaffold()
        case .connectedService(let serviceName):
            ConnectedServiceDetailScaffold(serviceName: serviceName)
        case .challenges:
            ChallengesListView()
        case .recoveryDashboard:
            RecoveryDashboardView()
        case .morningCheckin:
            MorningCheckinView()
        case .goalWizard:
            GoalWizardView()
        case .weeklyRecap:
            WeeklyRecapView()
        case .wellnessTrends:
            WellnessTrendsView()
        case .zoneAnalysis:
            ZoneAnalysisView()
        case .trainingLoad:
            TrainingLoadView()
        case .routeCreator:
            RouteCreatorView()
        case .badgeCabinet:
            BadgeCabinetView()
        case .shareRun(let run):
            ShareRunView(run: run)
        case .routeDetail(let route):
            RouteDetailScaffold(route: route)
        case .joinCoach, .myCoach:
            EmptyView()
        case .account:
            AccountScaffold()
        }
    }
}

/// P4.6: the general + button opens the one Add sheet for the runner's own log and plan.
private struct AddActivityRoute: View {
    @Environment(\.isCoachAccount) private var isCoachAccount
    @State private var model: AddSheetModel
    @State private var confirmsDiscard = false

    init(services: any RunSmartServiceProviding) {
        _model = State(initialValue: .runner(services: services))
    }

    var body: some View {
        AddSheetContent(model: model, showsAthleteHint: isCoachAccount, onFinish: { _, _ in }) {
            HStack(alignment: .top) {
                FlowHeader(destination: .addActivity)
                Spacer(minLength: 8)
                AddSheetCancelButton(model: model, confirmsDiscard: $confirmsDiscard)
                    .padding(.top, 8)
            }
        }
        .addSheetDiscardGuard(model: model, confirmsDiscard: $confirmsDiscard)
    }
}

private struct FlowHeader: View {
    var destination: SecondaryDestination
    @Environment(\.coachAssistantActive) private var coachAssistantActive

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            headerMark

            VStack(alignment: .leading, spacing: 6) {
                Text(destination.title)
                    .font(.displayMD)
                    .foregroundStyle(Color.textPrimary)
                Text(CoachAssistantCopy.apply(destination.subtitle, assistant: coachAssistantActive))
                    .font(.callout)
                    .foregroundStyle(Color.textSecondary)
            }
        }
        .padding(.top, 8)
    }

    /// Header mark. For third-party connected services (e.g. Garmin Connect) we must NOT pair the
    /// RunSmart logo with the service name — Garmin's API Brand Guidelines treat that as implying
    /// ownership of Garmin Connect. True only for destinations whose title itself is a vendor
    /// trademark (e.g. "Garmin Connect", "HealthKit"). Screens that merely display device-sourced
    /// data under a RunSmart-owned name (Recovery, Wellness Trends) attribute the device inline in
    /// their content instead and keep the normal RunSmart header.
    private var usesNeutralServiceMark: Bool {
        switch destination {
        case .connectedService: true
        default: false
        }
    }

    /// True only for Garmin Connect authentication — not other health surfaces.
    private var usesGarminConnectTile: Bool {
        switch destination {
        case .connectedService(let name): name.localizedCaseInsensitiveContains("garmin")
        default: false
        }
    }

    @ViewBuilder
    private var headerMark: some View {
        if usesGarminConnectTile {
            GarminConnectBrandMark.headerTile()
        } else if usesNeutralServiceMark {
            Image(systemName: destination.symbol)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Color.textSecondary)
                .frame(width: 58, height: 58)
                .background(Color.textTertiary.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        } else {
            RunSmartLogoMark(size: 58)
                .shadow(color: Color.accentPrimary.opacity(0.38), radius: 16)
        }
    }
}

/// The numbers and notes on a planned workout's screen.
enum WorkoutDetailFacts {
    /// Distance, time, pace. An unknown time is left out; an unknown pace says the effort in words.
    static func chips(for workout: WorkoutSummary) -> [String] {
        let written = workout.durationMinutes.flatMap { $0 > 0 ? "\($0) min" : nil }
        let time = written ?? PlanPresentationModels.plannedMinutes(for: workout).map { "~\($0) min" }
        let pace = StructuredWorkoutFactory.derivedPaceLabel(workout: workout) ?? TrainingMetrics.effortLabel(for: workout.kind)
        var seen = Set<String>()
        return [workout.distance, time, pace].compactMap { $0 }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// The workout's own note is already printed under the title, so a step does not repeat it.
    static func note(of step: WorkoutStep, in workout: WorkoutSummary) -> String {
        step.note == workout.detail ? "" : step.note
    }
}

private struct WorkoutDetailScaffold: View {
    @Environment(\.runSmartServices) private var services
    @Environment(\.coachAssistantActive) private var coachAssistantActive
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var coachLinks: CoachLinkStore
    @EnvironmentObject private var coachV2Gate: CoachV2Gate
    @EnvironmentObject private var session: SupabaseSession
    @Environment(\.dismiss) private var dismiss

    var workout: WorkoutSummary
    @State private var isRemoving = false
    @State private var isSendingToWatch = false
    @State private var watchMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Board WorkoutAthlete: label, big title, chips, then "Why".
            VStack(alignment: .leading, spacing: 12) {
                Text(verbatim: dayLabel.uppercased())
                    .font(.labelSM)
                    .tracking(1.7)
                    .foregroundStyle(Color.accentPrimary)
                Text(workout.title)
                    .font(.system(size: 38, weight: .heavy))
                    .tracking(-0.76)
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if workout.coachLocked {
                    CoachLockTag(coachName: lockCoachName, workout: workout)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { chips }
                    VStack(alignment: .leading, spacing: 8) { chips }
                }
                if !workout.detail.isEmpty {
                    Text(workout.detail)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.textBody)
                        .fixedSize(horizontal: false, vertical: true)
                }
                (Text("Why: ").bold().foregroundColor(Color.accentPrimary)
                    + Text(workoutPurpose).foregroundColor(Color.textBody))
                    .font(.bodyMDScaled)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }

            VStack(alignment: .leading, spacing: 0) {
                Text("STEPS")
                    .font(.labelSM)
                    .tracking(1.7)
                    .foregroundStyle(Color.textSecondary)
                Text(workout.workoutStructure?.isEmpty == false ? "From the saved plan structure." : "Estimated from the saved workout targets.")
                    .font(.labelLG.weight(.regular))
                    .foregroundStyle(Color.textSecondary)
                    .padding(.top, 2)
                if let steps = StructuredWorkoutFactory.makeSteps(for: workout) {
                    ForEach(steps) { step in
                        WorkoutStepRow(step: step, note: WorkoutDetailFacts.note(of: step, in: workout), isLast: step.id == steps.last?.id)
                    }
                } else {
                    Text("Workout breakdown unavailable for this plan item.")
                        .font(.bodySM)
                        .foregroundStyle(Color.textSecondary)
                        .padding(.vertical, 8)
                }
            }
            .padding(.top, 18)

            VStack(spacing: 0) {
                WorkoutListRow(title: "Warm-up stretches", symbol: "figure.flexibility") {}
                WorkoutListRow(title: "Add a route", symbol: "map") { router.open(.routeSelector) }
                WorkoutListRow(title: "Link a run", symbol: "link") { router.open(.addActivity) }
                if let lockReply {
                    // C8.5 AC 3 / AC 5 (P4): RunSmart can't move, amend or reshuffle a coach-set row.
                    CoachLockReplyView(reply: lockReply)
                        .padding(.vertical, 12)
                    // C8.15: the athlete may still skip or move it, after a confirm. v2 links only.
                    if AthleteCoachWorkoutRules.offersChange(workout, v2Enabled: coachV2Gate.isEnabled) {
                        AthleteCoachWorkoutChangeSection(workout: workout, coachName: lockCoachName,
                                                         ownerID: session.currentUserID)
                            .padding(.bottom, 12)
                    }
                } else {
                    WorkoutListRow(title: "Move this workout", symbol: "calendar.badge.clock") {
                        router.open(.reschedule(workout))
                    }
                    WorkoutListRow(title: "Change distance or pace", symbol: "slider.horizontal.3") {
                        router.open(.amendWorkout(workout))
                    }
                    WorkoutListRow(
                        title: CoachAssistantCopy.apply("Ask the coach to reshuffle the week.", assistant: coachAssistantActive),
                        symbol: "sparkles"
                    ) {
                        router.open(.planAdjustment)
                    }
                }
                // C8.5 AC 5: no remove on a coach-set row.
                if !workout.coachLocked {
                    WorkoutListRow(title: isRemoving ? "Removing" : "Remove workout", symbol: "trash", isDestructive: true, showsDivider: false) {
                        Task { await removeWorkout() }
                    }
                }
            }
            .padding(.top, 6)

            // No Outdoor / Treadmill picker: the recorder is GPS only, so a Treadmill choice
            // would still start a GPS run (release hand test 2026-12-04). Treadmill mode is its own story.
            Button {
                router.startRun(with: workout)
            } label: {
                Label("Start run", systemImage: "play.fill")
            }
            .buttonStyle(HeroCTAButtonStyle())
            .padding(.top, 22)

            if !workout.isComplete {
                Button {
                    isSendingToWatch = true
                    Task {
                        defer { isSendingToWatch = false }
                        do {
                            let current = await services.planWorkouts(from: Calendar.current.startOfDay(for: workout.scheduledDate), to: Calendar.current.startOfDay(for: workout.scheduledDate).addingTimeInterval(86400))
                            guard let saved = current.first(where: { $0.id == workout.id }) else { throw AppleWorkoutError.incompleteWorkout }
                            try await AppleWorkoutService.shared.send(saved)
                            watchMessage = "Scheduled in Apple Workout. Open Workout on your Watch to start. After the Watch syncs, use Sync in Apple Health connections to import your run."
                        } catch { watchMessage = error.localizedDescription }
                    }
                } label: {
                    Label(isSendingToWatch ? "Sending…" : "Send to Apple Watch", systemImage: "applewatch")
                }
                .buttonStyle(BoardSecondaryButtonStyle())
                .disabled(isSendingToWatch)
                .padding(.top, 10)
                Text("Follow this session in Apple's Workout app. Apple Health read access is needed to import the finished run.")
                    .font(.labelLG.weight(.regular))
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
            if let watchMessage = AppleWorkoutService.shared.lastIssue ?? watchMessage {
                Text(watchMessage)
                    .font(.bodySM)
                    .foregroundStyle(Color.textSecondary)
                    .padding(.top, 8)
                    .accessibilityIdentifier("appleWorkoutStatus")
            }
        }
        .padding(.top, 4)
        .padding(.bottom, CustomTabBar.contentAvoidancePadding)
    }

    @ViewBuilder
    private var chips: some View {
        ForEach(WorkoutDetailFacts.chips(for: workout), id: \.self) { WorkoutDetailChip(text: $0) }
        if let phase = workout.trainingPhase, !phase.isEmpty {
            WorkoutDetailChip(text: phase)
        }
    }

    /// "Today · Tue 1 Dec", or just the date on another day.
    private var dayLabel: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE d MMM"
        let date = formatter.string(from: workout.scheduledDate)
        return Calendar.current.isDateInToday(workout.scheduledDate) ? "Today · \(date)" : date
    }

    private var lockCoachName: String { CoachLockCopy.coachName(coachLinks.currentLink) }

    /// Nil for any row the athlete may change.
    private var lockReply: CoachLockReply? {
        CoachLockReplyBuilder.replyIfLocked(
            coachName: lockCoachName,
            workoutID: workout.id.uuidString,
            provider: WorkoutSummaryLockProvider(workouts: [workout])
        )
    }

    private var workoutPurpose: String {
        switch workout.kind {
        case .easy, .parkrun:
            return "Build aerobic habit with relaxed effort. The goal is finishing smooth, not proving fitness."
        case .tempo:
            return "Build controlled threshold fitness without turning the workout into a race."
        case .intervals:
            return "Practice faster running with full control and clean recoveries between efforts."
        case .hills:
            return "Build strength and running economy with short, powerful climbs."
        case .long:
            return "Grow endurance at conversational effort and keep the last third calm."
        case .race:
            return "Execute the plan with a patient start, steady middle, and focused finish."
        case .strength:
            return "Support stronger running mechanics without adding impact load."
        case .recovery:
            return "Absorb the week. Keep movement easy and leave fresher than you started."
        }
    }

    private func removeWorkout() async {
        guard !isRemoving else { return }
        isRemoving = true
        let removed = await services.removeWorkout(workoutID: workout.id)
        isRemoving = false
        if removed {
            dismiss()
        }
    }
}

private struct PlanAdjustmentScaffold: View {
    @EnvironmentObject private var router: AppRouter

    var body: some View {
        VStack(alignment: .leading, spacing: RunSmartSpacing.md) {
            GlassCard(glow: Color.lime) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Coach Assessment")
                    Text("Plan changes now write to your real CoachRunner training plan. Open a workout to move, remove, or start it; use the goal wizard to regenerate the block from the web coach.")
                        .font(.callout)
                        .foregroundStyle(Color.textBody)
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Available Changes")
                    ActionRow(title: "Regenerate Goal Plan", detail: "Create a new web-parity plan from your saved goal.", symbol: "target") {
                        router.open(.goalWizard)
                    }
                    ActionRow(title: "Add Missing Activity", detail: "Log a completed run so reports and plan context stay honest.", symbol: "plus.circle.fill") {
                        router.open(.addActivity)
                    }
                }
            }

            Button(action: { router.open(.addActivity) }) {
                Label("Add Missing Activity", systemImage: "plus.circle.fill")
            }
            .buttonStyle(NeonButtonStyle())
        }
    }
}

private struct RescheduleScaffold: View {
    @Environment(\.runSmartServices) private var services
    @Environment(\.dismiss) private var dismiss

    var workout: WorkoutSummary
    @State private var isSaving = false

    private var options: [(day: String, fit: String, detail: String, date: Date)] {
        let calendar = Calendar.current
        let start = Calendar.current.startOfDay(for: Date())
        return [
            ("Tomorrow", "Best fit", "Keeps the plan moving without inventing a new workout.", calendar.date(byAdding: .day, value: 1, to: start) ?? start),
            ("In 2 days", "Good", "Adds a little more recovery before the session.", calendar.date(byAdding: .day, value: 2, to: start) ?? start),
            ("Next week", "Caution", "Use only when this week is no longer realistic.", calendar.date(byAdding: .day, value: 7, to: start) ?? start)
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: RunSmartSpacing.md) {
            GlassCard(glow: Color.lime) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Moving", trailing: workout.distance)
                    Text(workout.title)
                        .font(.title2.bold())
                    Text("Coach Spark checks load spacing before suggesting a new day.")
                        .foregroundStyle(Color.mutedText)
                }
            }

            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                Button {
                    move(to: option.date)
                } label: {
                    GlassCard {
                        HStack(spacing: 12) {
                            Image(systemName: option.fit == "Best fit" ? "checkmark.circle.fill" : "calendar")
                                .foregroundStyle(option.fit == "Best fit" ? Color.lime : Color.mutedText)
                                .font(.title3)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(option.day)
                                    .font(.headline)
                                Text(option.detail)
                                    .font(.caption)
                                    .foregroundStyle(Color.mutedText)
                            }
                            Spacer()
                            Text(isSaving ? "Saving" : option.fit)
                                .font(.caption.bold())
                                .foregroundStyle(option.fit == "Caution" ? Color.orange : Color.lime)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(isSaving)
            }
        }
    }

    private func move(to date: Date) {
        Task {
            await moveAsync(to: date)
        }
    }

    private func moveAsync(to date: Date) async {
        isSaving = true
        let moved: Bool
        if Calendar.current.isDate(date, inSameDayAs: Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date())) ?? date) {
            moved = await services.pushWorkoutTomorrow(workoutID: workout.id)
        } else {
            moved = await services.moveWorkout(workoutID: workout.id, to: date)
        }
        isSaving = false
        if moved {
            dismiss()
        }
    }

}

private struct AmendWorkoutScaffold: View {
    @Environment(\.runSmartServices) private var services
    @Environment(\.dismiss) private var dismiss

    var workout: WorkoutSummary

    @State private var kind: WorkoutKind
    @State private var distanceKm: Double
    @State private var durationMinutes: Int
    @State private var paceMinutes: Int
    @State private var paceSeconds: Int
    @State private var notes: String
    @State private var isSaving = false
    @State private var failed = false

    private let kinds: [WorkoutKind] = [.easy, .tempo, .intervals, .hills, .long, .race, .recovery]

    init(workout: WorkoutSummary) {
        self.workout = workout
        _kind = State(initialValue: workout.kind)
        _distanceKm = State(initialValue: Self.distanceValue(from: workout.distance))
        _durationMinutes = State(initialValue: workout.durationMinutes ?? 30)
        let pace = workout.targetPaceSecondsPerKm ?? 0
        _paceMinutes = State(initialValue: max(0, pace / 60))
        _paceSeconds = State(initialValue: max(0, pace % 60))
        _notes = State(initialValue: workout.detail)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: RunSmartSpacing.md) {
            GlassCard(glow: Color.lime) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Amending", trailing: workout.weekday)
                    Text(workout.title)
                        .font(.title2.bold())
                    Text("Changes save to the active Supabase workout and refresh Today and Plan.")
                        .font(.callout)
                        .foregroundStyle(Color.mutedText)
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 14) {
                    SectionLabel(title: "Workout Type")
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(kinds, id: \.self) { item in
                            Button { kind = item } label: {
                                FlowSelectionTile(title: item.rawValue.capitalized, value: "", symbol: item.symbol, selected: kind == item)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 14) {
                    SectionLabel(title: "Targets")
                    DetailLine(label: "Distance", value: String(format: "%.1f km", distanceKm))
                    Slider(value: $distanceKm, in: 0...42.2, step: 0.1)
                        .tint(Color.lime)
                    Stepper("Duration: \(durationMinutes) min", value: $durationMinutes, in: 0...360, step: 5)
                    Stepper("Pace: \(paceMinutes):\(String(format: "%02d", paceSeconds)) /km", value: $paceMinutes, in: 0...12)
                    Stepper("Pace seconds: \(paceSeconds)", value: $paceSeconds, in: 0...59)
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(2...5)
                        .textFieldStyle(RunSmartTextFieldStyle())
                }
            }

            if failed {
                Text("Could not save this amendment. Check your connection and try again.")
                    .font(.callout)
                    .foregroundStyle(Color.red)
            }

            Button(action: saveTapped) {
                HStack {
                    if isSaving {
                        ButtonSpinner()
                    } else {
                        Label("Save Amendment", systemImage: "checkmark")
                    }
                }
            }
            .buttonStyle(NeonButtonStyle())
            .disabled(isSaving)
        }
    }

    private func saveTapped() {
        Task {
            await save()
        }
    }

    private func save() async {
        isSaving = true
        failed = false
        let pace = paceMinutes > 0 ? (paceMinutes * 60 + paceSeconds) : nil
        let patch = WorkoutPatch(
            kind: kind,
            distanceKm: distanceKm,
            durationMinutes: durationMinutes > 0 ? durationMinutes : nil,
            targetPaceSecondsPerKm: pace,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes
        )
        let saved = await services.amendWorkout(workoutID: workout.id, patch: patch)
        isSaving = false
        if saved {
            dismiss()
        } else {
            failed = true
        }
    }

    private static func distanceValue(from label: String) -> Double {
        let value = label
            .replacingOccurrences(of: "km", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Double(value) ?? 0
    }
}

/// P4.6: the Add sheet's Log a run mode. Saves a past run to history; never touches the plan.
struct AddRunLogForm: View {
    @Bindable var draft: AddRunLogDraft
    @Environment(\.runSmartServices) private var services
    @Environment(\.dynamicTypeSize) private var typeSize

    private let runKinds: [WorkoutKind] = [.easy, .long, .tempo, .intervals, .hills, .recovery, .race, .parkrun]

    var body: some View {
        VStack(alignment: .leading, spacing: RunSmartSpacing.md) {
            GlassCard(glow: Color.lime) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Type")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: typeSize.isAccessibilitySize ? 2 : 3), spacing: 10) {
                        ForEach(runKinds, id: \.self) { kind in
                            Button { draft.kind = kind } label: {
                                AddRunKindTile(kind: kind, selected: draft.kind == kind)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 14) {
                    SectionLabel(title: "Run")
                    if typeSize.isAccessibilitySize {
                        // The label above the value, so "Date" never wraps a letter per line.
                        Text("Date")
                        DatePicker("Date", selection: $draft.date, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                            .labelsHidden()
                    } else {
                        DatePicker("Date", selection: $draft.date, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        DetailLine(label: "Distance", value: String(format: "%.1f km", draft.distanceKm))
                        Slider(value: $draft.distanceKm, in: 0.5...42.2, step: 0.1)
                            .tint(Color.lime)
                    }
                    Stepper("Duration: \(draft.durationMinutes) min", value: $draft.durationMinutes, in: 5...360, step: 5)
                    TextField("Average heart rate (optional)", text: $draft.heartRateText)
                        .keyboardType(.numberPad)
                        .textFieldStyle(RunSmartTextFieldStyle())
                    TextField("Notes", text: $draft.notes, axis: .vertical)
                        .lineLimit(2...4)
                        .textFieldStyle(RunSmartTextFieldStyle())
                }
            }

            if let savedRun = draft.savedRun {
                Label("Saved \(String(format: "%.1f", savedRun.distanceMeters / 1_000)) km to your training history.", systemImage: "checkmark.seal.fill")
                    .font(.callout.bold())
                    .foregroundStyle(Color.lime)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.lime.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            Button(action: saveRunTapped) {
                HStack {
                    if draft.isSaving {
                        ButtonSpinner()
                    } else if draft.savedRun != nil {
                        Label("Saved", systemImage: "checkmark.seal.fill")
                    } else {
                        Label("Save run", systemImage: "checkmark")
                    }
                }
            }
                .buttonStyle(NeonButtonStyle())
                .disabled(!draft.canSave)
        }
    }

    private func saveRunTapped() {
        Task {
            await saveRun()
        }
    }

    private func saveRun() async {
        guard draft.canSave else { return }
        draft.isSaving = true
        let revision = draft.revision
        let hr = Int(draft.heartRateText.trimmingCharacters(in: .whitespacesAndNewlines))
        let run = await services.saveManualRun(
            kind: draft.kind,
            date: draft.date,
            distanceKm: draft.distanceKm,
            durationMinutes: draft.durationMinutes,
            averageHeartRateBPM: hr,
            notes: draft.notes
        )
        draft.finishSave(run, revision: revision)
    }
}

private struct RouteSelectorScaffold: View {
    @Environment(\.runSmartServices) private var services
    @EnvironmentObject private var router: AppRouter
    @State private var allSuggestions: [RouteSuggestion] = []
    @State private var selectedRouteID: String?
    @State private var isLoading = false
    @State private var distanceFilter: Double? = nil

    private let filterOptions: [Double?] = [nil, 3, 5, 8, 10, 15]

    var body: some View {
        VStack(alignment: .leading, spacing: RunSmartSpacing.md) {

            // Distance filter bar
            RouteDistanceFilterBar(options: filterOptions, selected: $distanceFilter)

            // Route buckets
            if isLoading {
                HStack(spacing: 10) {
                    ProgressView().tint(Color.lime)
                    Text("Finding routes near you")
                        .font(.callout)
                        .foregroundStyle(Color.mutedText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Color.textPrimary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if allSuggestions.isEmpty {
                RouteDiscoveryEmptyCard(
                    title: "No routes found",
                    message: "Record a GPS run or enable location to generate nearby loops.",
                    systemImage: "point.topleft.down.curvedto.point.bottomright.up"
                )
            } else {
                routeBuckets
            }

            Button {
                guard let selectedRoute else { return }
                Analytics.trackRouteUsedForRun(routeKind: selectedRoute.kind.rawValue, source: "route_selector")
                router.startRun(with: router.plannedWorkout, route: selectedRoute)
            } label: {
                Text(selectedRoute == nil ? "No Route Available" : "Use This Route")
            }
                .buttonStyle(NeonButtonStyle())
                .disabled(selectedRoute == nil)
        }
        .task { await load() }
        .onChange(of: displayedRouteIDs) { _, ids in
            reconcileSelection(with: ids)
        }
    }

    // MARK: - Buckets

    private var displayed: [RouteSuggestion] {
        RouteSuggestionRanker.filter(allSuggestions, targetDistanceKm: distanceFilter)
    }

    private var benchmarks: [RouteSuggestion] {
        displayed.filter { $0.kind == .benchmark }
    }

    private var myRoutes: [RouteSuggestion] {
        displayed.filter { $0.kind == .saved || $0.kind == .past }
    }

    private var generatedNearby: [RouteSuggestion] {
        displayed.filter { $0.kind == .generated }
    }

    @ViewBuilder
    private var routeBuckets: some View {
        let hasAny = !benchmarks.isEmpty || !myRoutes.isEmpty || !generatedNearby.isEmpty

        if !hasAny {
            RouteDiscoveryEmptyCard(
                title: "No matching routes",
                message: "Try a different distance filter.",
                systemImage: "slider.horizontal.3"
            )
        } else {
            if !benchmarks.isEmpty {
                RouteDiscoverySectionHeader(title: "Benchmarks", count: benchmarks.count)
                ForEach(benchmarks) { r in
                    FullBleedRouteCard(
                        suggestion: r,
                        isSelected: r.id == selectedRouteID,
                        onTap: { selectedRouteID = r.id },
                        onDetail: r.savedRouteID == nil ? nil : { openRouteDetail(r) }
                    )
                }
            }

            if !myRoutes.isEmpty {
                RouteDiscoverySectionHeader(title: "My Routes", count: myRoutes.count)
                ForEach(myRoutes) { r in
                    FullBleedRouteCard(
                        suggestion: r,
                        isSelected: r.id == selectedRouteID,
                        onTap: { selectedRouteID = r.id },
                        onDetail: r.savedRouteID == nil ? nil : { openRouteDetail(r) }
                    )
                }
            }

            if !generatedNearby.isEmpty {
                RouteDiscoverySectionHeader(title: "Generated Nearby", count: generatedNearby.count)
                ForEach(generatedNearby) { r in
                    FullBleedRouteCard(suggestion: r, isSelected: r.id == selectedRouteID) {
                        selectedRouteID = r.id
                    }
                }
            }
        }
    }

    /// Strictly the visible selection. The previous fallback resolved against
    /// `allSuggestions`, so an active distance filter could start a route that
    /// was filtered off screen and rendered nowhere as selected.
    private var selectedRoute: RouteSuggestion? {
        displayed.first(where: { $0.id == selectedRouteID })
    }

    private var displayedRouteIDs: [String] {
        displayed.map(\.id)
    }

    private func reconcileSelection(with ids: [String]) {
        if let selectedRouteID, ids.contains(selectedRouteID) { return }
        selectedRouteID = ids.first
    }

    private func openRouteDetail(_ suggestion: RouteSuggestion) {
        guard let savedRouteID = suggestion.savedRouteID else { return }
        Task {
            let routes = await services.savedRoutes()
            guard let route = routes.first(where: { $0.id == savedRouteID }) else { return }
            await MainActor.run {
                router.open(.routeDetail(route))
            }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        async let rankedTask = services.rankedRouteSuggestions(targetDistanceKm: nil)
        let location = await LocationLookupService.shared.currentLocation()
        let generated = await generatedSuggestions(around: location)
        let ranked = await rankedTask
        allSuggestions = mergedSuggestions(ranked + generated)
        reconcileSelection(with: displayedRouteIDs)
    }

    private func generatedSuggestions(around location: CLLocationCoordinate2D?) async -> [RouteSuggestion] {
        guard let location else { return [] }
        let generated = await services.nearbyLoopRoutes(around: location, distancesKm: [5, 8, 10])
        return generated.map { suggestion in
            var enriched = suggestion
            enriched.recommendationReason = RouteSuggestionRanker.reason(
                kind: .generated,
                distanceKm: suggestion.distanceKm,
                targetDistanceKm: nil,
                isFavorite: false,
                daysSinceLastRun: nil
            )
            return enriched
        }
    }

    private func mergedSuggestions(_ suggestions: [RouteSuggestion]) -> [RouteSuggestion] {
        var seen = Set<String>()
        return suggestions.filter { suggestion in
            guard !seen.contains(suggestion.id) else { return false }
            seen.insert(suggestion.id)
            return true
        }
    }
}

private struct RunReportScaffold: View {
    @Environment(\.runSmartServices) private var services
    @EnvironmentObject private var session: SupabaseSession
    var activity: DBGarminActivity
    @State private var routePoints: [RunRoutePoint] = []
    @State private var report: RunReportDetail?
    @State private var isGenerating = false
    @State private var generationFailed = false
    @State private var showSaveRouteSheet = false
    @State private var isLoadingRoutePoints = true
    @State private var garminDeviceName: String?

    private var garminSourceLabel: String {
        RunSmartAttribution.garminDeviceLabel(
            deviceName: activity.deviceName,
            fallbackGarminDeviceName: garminDeviceName
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: RunSmartSpacing.md) {
            GlassCard(glow: Color.lime) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Run Summary", trailing: activity.relativeStartLabel)
                    Text(activity.sportLabel)
                        .font(.title2.bold())
                    Text(garminSourceLabel)
                        .font(.caption)
                        .foregroundStyle(Color.textTertiary)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        MetricBadge(title: "Distance", value: activity.distanceKmLabel)
                        MetricBadge(title: "Moving time", value: activity.durationLabel)
                        MetricBadge(title: "Avg Pace", value: paceLabel)
                        MetricBadge(title: "Avg HR", value: heartRateLabel)
                    }
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Details")
                    DetailLine(label: "Started", value: startTimeLabel)
                    DetailLine(label: "Elevation", value: elevationLabel)
                    DetailLine(label: "Calories", value: caloriesLabel)
                    DetailLine(label: "Source", value: garminSourceLabel)
                }
            }

            if let report {
                PostRunLearningCard(run: garminRunWithRoutePoints, outcome: nil, report: report)
                RunReportCoachNotesCard(report: report)
                BenchmarkComparisonLoaderView(run: garminRunWithRoutePoints)
                RunReportRichSignalsCard(report: report)
                RunReportNextWorkoutCard(report: report)
            } else {
                PostRunLearningCard(
                    run: garminRunWithRoutePoints,
                    outcome: nil,
                    report: nil,
                    isProcessing: isGenerating
                )
                GlassCard {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel(title: "Coach Report")
                        Text(generationFailed ? "No coach report yet. Report generation failed, but you can retry from this real activity." : "No coach report yet.")
                            .font(.callout)
                            .foregroundStyle(Color.mutedText)
                        Button(isGenerating ? "Generating..." : "Generate Report", action: generateReportTapped)
                        .buttonStyle(NeonButtonStyle())
                        .disabled(isGenerating)
                    }
                }
            }

            GlassCard(padding: 8, glow: routePoints.isEmpty ? nil : Color.lime) {
                RouteMapView(points: routePoints, title: routePoints.isEmpty ? nil : "Run Route")
                    .frame(height: 210)
            }

            if routePoints.count >= RouteMatchingService.minimumRoutePoints {
                Button {
                    showSaveRouteSheet = true
                } label: {
                    Label("Save Route", systemImage: "map.fill")
                        .font(.buttonLabel)
                        .foregroundStyle(Color.accentPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(Color.accentPrimary.opacity(0.10), in: Capsule())
                        .overlay(Capsule().stroke(Color.accentPrimary.opacity(0.55), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Save this Garmin route to your route library.")
            } else if isLoadingRoutePoints {
                HStack(spacing: 8) {
                    ProgressView()
                        .tint(Color.textSecondary)
                    Text("Loading Garmin route points.")
                        .font(.caption)
                        .foregroundStyle(Color.textSecondary)
                }
                .padding(.horizontal, 4)
            } else if !isLoadingRoutePoints {
                HStack(spacing: 8) {
                    Image(systemName: "map")
                        .foregroundStyle(Color.textSecondary)
                    Text(routePoints.isEmpty ? "No Garmin map data for this activity. Route saving, matching, and benchmark comparisons need GPS points; the run report still works." : "This Garmin map has too few GPS points to save as a repeatable route; the run report still works.")
                        .font(.caption)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 4)
            }

            Text("Saved to your history")
                .font(.caption.bold())
                .foregroundStyle(Color.lime)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.lime.opacity(0.11))
                .clipShape(Capsule(style: .continuous))
        }
        .sheet(isPresented: $showSaveRouteSheet) {
            if let run = garminRunWithRoutePoints {
                SaveRouteSheet(run: run)
                    .preferredColorScheme(.light)
            }
        }
        .task(id: activity.id) { await loadActivityReport() }
    }

    private func loadGarminDeviceFallback() async {
        let statuses = await services.deviceStatuses()
        garminDeviceName = statuses.first { $0.provider == "Garmin Connect" }?.deviceName
    }

    private var garminRunWithRoutePoints: RecordedRun? {
        guard var run = activity.toRecordedRun() else { return nil }
        run.routePoints = routePoints
        return run
    }

    private func generateReportTapped() {
        Task {
            await generateReport()
        }
    }

    private func loadActivityReport() async {
        async let deviceFallbackTask: Void = loadGarminDeviceFallback()
        isLoadingRoutePoints = true
        routePoints = activity.toRecordedRun()?.routePoints ?? []
        if routePoints.isEmpty, let authUserID = session.currentUserID {
            routePoints = await GarminBridge.shared.activityRoutePoints(activityID: activity.activityId, authUserID: authUserID)
        }
        isLoadingRoutePoints = false
        if var run = activity.toRecordedRun() {
            if !routePoints.isEmpty { run.routePoints = routePoints }
            report = await services.runReport(for: run)
        }
        await deviceFallbackTask
    }

    private func generateReport() async {
        guard var run = activity.toRecordedRun() else { return }
        if !routePoints.isEmpty { run.routePoints = routePoints }
        isGenerating = true
        generationFailed = false
        Analytics.trackRunReportGenerateTapped(source: "garmin_activity")
        defer { isGenerating = false }
        if let generated = await services.generateRunReportIfMissing(for: run) {
            report = generated
            Analytics.trackRunReportGenerateSucceeded(source: "garmin_activity")
        } else {
            generationFailed = true
            Analytics.trackRunReportGenerateFailed(source: "garmin_activity")
        }
    }

    private var paceLabel: String {
        if let pace = activity.avgPaceSPerKm, pace > 0 {
            let s = Int(pace.rounded())
            return String(format: "%d:%02d", Int32(s / 60), Int32(s % 60))
        }
        guard let duration = activity.durationS, let meters = activity.distanceM, meters > 0 else {
            return "--"
        }
        let s = Int((duration / (meters / 1000)).rounded())
        return String(format: "%d:%02d", Int32(s / 60), Int32(s % 60))
    }

    private var heartRateLabel: String {
        guard let avgHr = activity.avgHr else { return "--" }
        return "\(avgHr) bpm"
    }

    private var elevationLabel: String {
        guard let elevation = activity.elevationGainM else { return "--" }
        return "\(Int(elevation.rounded())) m"
    }

    private var caloriesLabel: String {
        guard let calories = activity.calories else { return "--" }
        return "\(Int(calories.rounded())) kcal"
    }

    private var startTimeLabel: String {
        guard let date = activity.startDate else { return "--" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}

private struct RunReportDetailScaffold: View {
    @Environment(\.runSmartServices) private var services
    @EnvironmentObject private var router: AppRouter
    private let originalRunID: UUID?
    @State private var report: RunReportDetail
    @State private var isGenerating = false
    @State private var generationFailed = false
    @State private var reportRun: RecordedRun?
    @State private var isLoadingRun = true
    @State private var showSaveRouteSheet = false
    @State private var runRevision = 0
    @State private var matchedSavedRoute: SavedRoute?

    init(report: RunReportDetail, run: RecordedRun? = nil) {
        _report = State(initialValue: report)
        _reportRun = State(initialValue: run)
        originalRunID = run?.id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: RunSmartSpacing.md) {
            // Story 3.2 (A10): the coach's note is pinned above the stats and the map.
            AthleteRunFeedbackSection(run: reportRun)
            GlassCard(glow: Color.lime) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Run Summary", trailing: report.dateLabel)
                    Text(report.displayTitle)
                        .font(.title2.bold())
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        MetricBadge(title: "Distance", value: report.distance)
                        MetricBadge(title: "Moving time", value: report.duration)
                        MetricBadge(title: "Avg Pace", value: report.averagePace)
                        MetricBadge(title: "Avg HR", value: report.averageHeartRate)
                        if let rpeLabel {
                            MetricBadge(title: "RPE", value: rpeLabel)
                        }
                    }
                    Text(report.displaySource)
                        .font(.caption.bold())
                        .foregroundStyle(Color.lime)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.lime.opacity(0.11))
                        .clipShape(Capsule(style: .continuous))
                }
            }
            .modifier(AthleteMapControl(run: reportRun, detail: true))
            if let reportRun, !reportRun.routePoints.isEmpty {
                GlassCard(padding: 8, glow: Color.lime) {
                    RouteMapView(points: reportRun.routePoints, title: "Run Route")
                        .frame(height: 210)
                }
                if let matchedSavedRoute {
                    Button {
                        router.open(.routeDetail(matchedSavedRoute))
                    } label: {
                        Label("Saved Route · \(matchedSavedRoute.name)", systemImage: "checkmark.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(NeonButtonStyle())
                } else if reportRun.routePoints.count >= RouteMatchingService.minimumRoutePoints {
                    Button {
                        showSaveRouteSheet = true
                    } label: {
                        Label("Save Route", systemImage: "map.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(NeonButtonStyle())
                    .accessibilityHint("Save this route once to compare repeat runs with your previous run, best and average.")
                }
            }
            if isLoadingRun && reportRun == nil {
                ProgressView("Loading recorded route…")
                    .frame(maxWidth: .infinity)
            } else {
                BenchmarkComparisonLoaderView(run: reportRun)
            }
            RunReportCoachNotesCard(report: report)
            if let reportRun {
                RunShareSection(payload: .runReport(report), routePoints: reportRun.routePoints, run: reportRun)
            } else {
                ProgressShareCard(payload: .runReport(report))
                ProgressShareButton(payload: .runReport(report))
            }
            PostRunLearningCard(run: reportRun, outcome: nil, report: report, isProcessing: isGenerating)
            if !report.hasGeneratedReport {
                generateReportCard
            }
            RunReportRichSignalsCard(report: report)
            RunReportNextWorkoutCard(report: report)
        }
        .task(id: "\(report.runID)-\(runRevision)") {
            await loadReportRun()
        }
        .sheet(isPresented: $showSaveRouteSheet, onDismiss: { runRevision += 1 }) {
            if let reportRun {
                SaveRouteSheet(run: reportRun)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .runSmartRoutesDidChange)) { _ in
            runRevision += 1
        }
        .onReceive(NotificationCenter.default.publisher(for: .runSmartRunsDidChange)) { _ in
            runRevision += 1
        }
        .onReceive(NotificationCenter.default.publisher(for: .runSmartReportsDidChange)) { _ in
            Task { await reloadReportIfNeeded() }
        }
    }

    private var generateReportCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(title: "Generate Coach Report")
                Text(generationFailed ? "Report generation failed. Check your connection and try again." : "Create a full coach report from this real activity and save it under Recent Run Reports.")
                    .font(.callout)
                    .foregroundStyle(Color.mutedText)
                Button(isGenerating ? "Generating..." : "Generate Report", action: generateReportTapped)
                .buttonStyle(NeonButtonStyle())
                .disabled(isGenerating)
            }
        }
    }

    private var rpeLabel: String? {
        reportRun?.rpe.map { "\($0)/10" }
    }

    private func generateReportTapped() {
        Task {
            await generateReport()
        }
    }

    private func generateReport() async {
        isGenerating = true
        generationFailed = false
        Analytics.trackRunReportGenerateTapped(source: "run_report_detail")
        defer { isGenerating = false }

        if let generated = await services.generateRunReportIfMissing(forRunID: report.runID) {
            report = generated
            await loadReportRun()
            RunSmartHaptics.success()
            Analytics.trackRunReportGenerateSucceeded(source: "run_report_detail")
        } else {
            generationFailed = true
            Analytics.trackRunReportGenerateFailed(source: "run_report_detail")
        }
    }

    private func loadReportRun() async {
        let recorded = await services.recordedRun(forReportRunID: originalRunID?.uuidString ?? report.runID)
        let routes = await services.savedRoutes()
        guard !Task.isCancelled else { return }
        reportRun = recorded
        matchedSavedRoute = routes.first { $0.id == recorded?.routeMatchResult?.routeID }
        isLoadingRun = false
    }

    private func reloadReportIfNeeded() async {
        if let generated = await services.generateRunReportIfMissing(forRunID: report.runID) {
            report = generated
        }
        await loadReportRun()
    }
}

private struct RunReportCoachNotesCard: View {
    var report: RunReportDetail
    @Environment(\.coachAssistantActive) private var coachAssistantActive

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(
                    title: CoachAssistantCopy.apply(
                        report.hasGeneratedReport ? "Coach Notes" : "Coach Report",
                        assistant: coachAssistantActive
                    ),
                    trailing: scoreLabel
                )
                DetailLine(label: "Insight", value: report.notes.summary)
                if report.hasGeneratedReport {
                    DetailLine(label: "Effort", value: report.notes.effort)
                    DetailLine(label: "Recovery", value: report.notes.recovery)
                } else {
                    Text(CoachAssistantCopy.apply("This is a real activity, but no generated coach report has been saved yet.", assistant: coachAssistantActive))
                        .font(.callout)
                        .foregroundStyle(Color.mutedText)
                }
            }
        }
    }

    private var scoreLabel: String? {
        report.coachScore.map { "Score \($0)" }
    }
}

private struct RunReportRichSignalsCard: View {
    var report: RunReportDetail

    var body: some View {
        if hasSignals {
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Run Breakdown")
                    if let insights = report.notes.keyInsights, !insights.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Key Insights")
                                .font(.caption.bold())
                                .foregroundStyle(Color.mutedText)
                            ForEach(insights, id: \.self) { insight in
                                Label(insight, systemImage: "sparkle")
                                    .font(.callout)
                                    .foregroundStyle(Color.textBody)
                            }
                        }
                    }
                    if let pacing = report.notes.pacing, !pacing.isEmpty {
                        DetailLine(label: "Pacing", value: pacing)
                    }
                    if let biomechanics = report.notes.biomechanics, !biomechanics.isEmpty {
                        DetailLine(label: "Biomechanics", value: biomechanics)
                    }
                    if let recovery = report.notes.recoveryTimeline, !recovery.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Recovery Timeline")
                                .font(.caption.bold())
                                .foregroundStyle(Color.mutedText)
                            ForEach(recovery, id: \.self) { step in
                                Label(step, systemImage: "clock.arrow.circlepath")
                                    .font(.callout)
                                    .foregroundStyle(Color.textBody)
                            }
                        }
                    }
                }
            }
        }
    }

    private var hasSignals: Bool {
        report.notes.keyInsights?.isEmpty == false ||
        report.notes.pacing?.isEmpty == false ||
        report.notes.biomechanics?.isEmpty == false ||
        report.notes.recoveryTimeline?.isEmpty == false
    }
}

private struct RunReportNextWorkoutCard: View {
    @Environment(\.runSmartServices) private var services
    var report: RunReportDetail
    @State private var isSaving = false
    @State private var saveState: SaveState = .idle

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(title: "Recommended Next Run")
                if let next = report.structuredNextWorkout {
                    DetailLine(label: "Workout", value: next.title)
                    if let date = next.dateLabel { DetailLine(label: "Date", value: date) }
                    if let distance = next.distance { DetailLine(label: "Distance", value: distance) }
                    if let target = next.displayTarget { DetailLine(label: "Target", value: target) }
                    if let notes = next.displayNotes { DetailLine(label: "Notes", value: notes) }

                    if next.isAlreadyInPlan {
                        AlreadyInPlanLine()
                    } else {
                        Button {
                            Task { await save(next) }
                        } label: {
                            HStack {
                                Image(systemName: "figure.run")
                                Text(saveState.buttonTitle(isSaving: isSaving))
                                    .font(.buttonLabel)
                                Spacer()
                            }
                            .foregroundStyle(Color.onAccent)
                            .padding(.horizontal, 16)
                            .frame(height: 50)
                            .background(Color.lime, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(isSaving || saveState == .saved)

                        if saveState == .failed {
                            Text(saveFailureMessage)
                                .font(.caption)
                                .foregroundStyle(Color.accentHeart)
                        }
                    }
                } else {
                    Text(report.notes.nextSessionNudge)
                        .font(.callout)
                        .foregroundStyle(Color.mutedText)
                }
            }
        }
    }

    private var saveFailureMessage: String {
        PostRunSuggestedWorkoutSaveCopy.failureMessage
    }

    private func save(_ next: StructuredNextWorkout) async {
        isSaving = true
        saveState = .idle
        let saved = await services.saveSuggestedWorkout(next, from: report)
        isSaving = false
        saveState = saved ? .saved : .failed
        if saved { RunSmartHaptics.success() }
    }

    private enum SaveState {
        case idle
        case saved
        case failed

        func buttonTitle(isSaving: Bool) -> String {
            if isSaving { return "Saving..." }
            switch self {
            case .idle: return "Save to Training Plan"
            case .saved: return "Saved to Plan"
            case .failed: return "Try Saving Again"
            }
        }
    }
}

private struct AudioCuesScaffold: View {
    @ObservedObject private var cues = LocalRunCueService.shared
    @ObservedObject private var coach = VoiceCoachService.shared
    @Environment(\.coachAssistantActive) private var coachAssistantActive
    @AppStorage("runAutoPauseEnabled") private var autoPause = true
    @AppStorage(RunLiveActivityCoordinator.enabledKey) private var liveActivity = true
    @AppStorage(OnDeviceDebrief.optInKey) private var onDeviceDebrief = false
    @State private var systemAllowsLiveActivities = ActivityAuthorizationInfo().areActivitiesEnabled
    @State private var onDeviceDebriefReady = OnDeviceDebrief.isOffered
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(alignment: .leading, spacing: RunSmartSpacing.md) {
            GlassCard(glow: Color.lime) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Offline run cues")
                    Toggle("Spoken run cues", isOn: $cues.settings.enabled)
                    Picker("Announce", selection: $cues.settings.cadence) {
                        ForEach(RunCueSettings.Cadence.allCases) { cadence in
                            Text(cadence.label).tag(cadence)
                        }
                    }
                    Toggle("Distance", isOn: $cues.settings.distance)
                    Toggle("Split pace", isOn: $cues.settings.pace)
                    Toggle("Moving time", isOn: $cues.settings.time)
                    Text("Start, pause, resume and finish are announced too. Works offline, including guest runs.")
                        .font(.caption).foregroundStyle(Color.mutedText)
                    Text(CoachCueSpeech.spokenLanguageNote)
                        .font(.caption).foregroundStyle(Color.mutedText)
                }
            }
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Run preferences")
                    Toggle("Auto-pause at stops", isOn: $autoPause)
                    Text("Pauses after 8 seconds below 0.5 m/s. Manual pauses resume only when you tap Resume.")
                        .font(.caption).foregroundStyle(Color.mutedText)
                    Toggle("Live Activity on Lock Screen", isOn: $liveActivity)
                        .disabled(!systemAllowsLiveActivities)
                    Text(systemAllowsLiveActivities
                         ? "Shows time, distance and pace on the Lock Screen and Dynamic Island while you run, with Pause and Finish."
                         : "Turned off in iOS Settings. Open Settings, then CoachRunner, then Live Activities.")
                        .font(.caption).foregroundStyle(Color.mutedText)
                    Toggle(CoachAssistantCopy.apply("Extra AI coach cues", assistant: coachAssistantActive), isOn: Binding(get: { coach.isEnabled }, set: { coach.setEnabled($0) }))
                    Text("AI cues need a signed-in account and an internet connection.")
                        .font(.caption).foregroundStyle(Color.mutedText)
                    if onDeviceDebriefReady {
                        Toggle("Post-run summary on this iPhone", isOn: $onDeviceDebrief)
                        Text("Experimental. Apple Intelligence writes your post-run summary on this iPhone. If it can't, CoachRunner writes it online as usual. Either way, it's saved to your account like your other summaries.")
                            .font(.caption).foregroundStyle(Color.mutedText)
                    }
                }
            }
            RunnerWeightSettingsView()
        }
        .task {
            // Follow the iOS setting while this screen is open (for example after the runner
            // turns Live Activities on in Settings and comes back).
            let info = ActivityAuthorizationInfo()
            systemAllowsLiveActivities = info.areActivitiesEnabled
            for await enabled in info.activityEnablementUpdates {
                systemAllowsLiveActivities = enabled
            }
        }
        // Apple Intelligence is turned on in iOS Settings; re-check when the runner comes back.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { onDeviceDebriefReady = OnDeviceDebrief.isOffered }
        }
    }
}

private struct LapMarkerScaffold: View {
    @Environment(\.runRecorder) private var recorder

    var body: some View {
        VStack(alignment: .leading, spacing: RunSmartSpacing.md) {
            GlassCard(glow: Color.lime) {
                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel(title: "Current Run")
                    if recorder.phase == .recording || recorder.phase == .paused {
                        Text(recorder.distanceLabel + " km")
                            .font(.system(size: 48, weight: .bold, design: .rounded))
                        HStack {
                            MetricBadge(title: "Moving time", value: recorder.movingLabel)
                            MetricBadge(title: "Pace", value: recorder.currentPaceLabel + " /km")
                        }
                    } else {
                        Text("No active run")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Color.mutedText)
                        Text("Start a GPS run on the Run tab to capture splits and lap markers.")
                            .font(.caption)
                            .foregroundStyle(Color.mutedText)
                    }
                }
            }
        }
    }
}

private struct PostRunSummaryScaffold: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.coachAssistantActive) private var coachAssistantActive
    var run: RecordedRun?

    private var distanceLabel: String {
        guard let run else { return "--" }
        return String(format: "%.2f km", run.distanceMeters / 1000)
    }

    private var paceLabel: String {
        guard let run, run.averagePaceSecondsPerKm > 0 else { return "--" }
        let s = Int(run.averagePaceSecondsPerKm)
        return String(format: "%d:%02d", Int32(s / 60), Int32(s % 60))
    }

    private var timeLabel: String {
        guard let run else { return "--" }
        return RunRecorder.timeLabel(run.movingTimeSeconds)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: RunSmartSpacing.md) {
            GlassCard(glow: Color.lime) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: run == nil ? "Run Not Saved" : "Run Complete")
                    HStack {
                        MetricBadge(title: "Distance", value: distanceLabel)
                        MetricBadge(title: "Avg Pace", value: paceLabel)
                        MetricBadge(title: "Moving time", value: timeLabel)
                    }
                    Text(statusCopy)
                        .font(.callout)
                        .foregroundStyle(Color.textBody)
                }
            }

            if let run, !run.routePoints.isEmpty {
                GlassCard(padding: 8, glow: Color.lime) {
                    RouteMapView(points: run.routePoints, title: "Your Route")
                        .frame(height: 160)
                }
            }

            Button("Done") {
                dismiss()
            }
                .buttonStyle(NeonButtonStyle())
        }
    }

    private var statusCopy: String {
        if run == nil {
            return "CoachRunner could not find completed run metrics for this summary. Return to the Run tab and try finishing again."
        }
        return CoachAssistantCopy.apply("Run saved. Great work - your coach will factor this into the plan.", assistant: coachAssistantActive)
    }
}

private struct VoiceCoachingScaffold: View {
    @EnvironmentObject private var session: SupabaseSession

    private var tone: CoachingTone {
        CoachingTone.voiceTone(for: session.onboardingProfile.coachingTone)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: RunSmartSpacing.md) {
            GlassCard(glow: Color.lime) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Voice Coaching")
                    Text("Wording and the system voice follow \(CoachingTone.displayLabel(for: session.onboardingProfile.coachingTone)).")
                        .font(.callout)
                    Text(CoachCueSpeech.spokenLanguageNote)
                        .font(.caption)
                        .foregroundStyle(Color.mutedText)
                }
            }

            VoicePreviewCard(text: CoachCueSpeech.splitLine(
                facts: "1 kilometer. Split pace 5 minutes 0 seconds per kilometer. Moving time 5 minutes 0 seconds.",
                tone: tone
            ))
        }
    }
}

private struct CoachingToneScaffold: View {
    @EnvironmentObject private var session: SupabaseSession
    @State private var isSaving = false

    private var currentLabel: String {
        CoachingTone.displayLabel(for: session.onboardingProfile.coachingTone)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: RunSmartSpacing.md) {
            GlassCard(glow: Color.lime) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Coach Personality")
                    if !CoachingTone.options.map(\.label).contains(currentLabel) {
                        Text("Saved tone is \(currentLabel). Pick one of the three to replace it.")
                            .font(.caption)
                            .foregroundStyle(Color.mutedText)
                    }
                    ForEach(CoachingTone.options) { tone in
                        Button {
                            Task { await save(tone) }
                        } label: {
                            FlowSelectionTile(
                                title: tone.label,
                                value: tone.detail,
                                symbol: tone.symbol,
                                selected: currentLabel == tone.label
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(isSaving)
                    }
                }
            }

            Text(CoachCueSpeech.spokenLanguageNote)
                .font(.caption)
                .foregroundStyle(Color.mutedText)

            VoicePreviewCard(text: CoachCueSpeech.splitLine(
                facts: "1 kilometer. Split pace 5 minutes 0 seconds per kilometer. Moving time 5 minutes 0 seconds.",
                tone: CoachingTone.voiceTone(for: currentLabel)
            ))
        }
    }

    private func save(_ tone: CoachingTone) async {
        isSaving = true
        await session.saveCoachingTone(tone.label)
        isSaving = false
    }
}

private struct TrainingDataEditor: View {
    @Environment(\.runSmartServices) private var services
    @EnvironmentObject private var session: SupabaseSession
    @Environment(\.dismiss) private var dismiss

    @State private var selectedExperience = ""
    @State private var ageText = ""
    @State private var weeklyDistanceKm = 0.0
    @State private var selectedSource: TrainingDataSource = .manual
    @State private var daysPerWeek = 4
    @State private var recentRuns: [RecordedRun] = []
    @State private var isSaving = false
    @State private var saved = false
    @State private var failed = false

    private let experiences = ["Beginner", "Intermediate", "Advanced", "Competitive"]

    var body: some View {
        VStack(alignment: .leading, spacing: RunSmartSpacing.md) {
            if let estimate = estimatedWeeklyDistance {
                GlassCard(glow: Color.lime) {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel(title: "Detected Baseline", trailing: estimateSource.displayName)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(String(format: "%.1f", estimate))
                                .font(.metric)
                                .monospacedDigit()
                            Text("km / week")
                                .font(.bodyMD.weight(.semibold))
                                .foregroundStyle(Color.textSecondary)
                        }
                        Button {
                            weeklyDistanceKm = estimate
                            selectedSource = estimateSource
                        } label: {
                            Label("Use Estimate", systemImage: "checkmark.seal.fill")
                        }
                        .buttonStyle(NeonButtonStyle())
                    }
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 14) {
                    SectionLabel(title: "Running Experience")
                    ForEach(experiences, id: \.self) { exp in
                        Button { selectedExperience = exp } label: {
                            FlowSelectionTile(title: exp, value: experienceDetail(exp), symbol: "figure.run", selected: selectedExperience == exp)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Age")
                    TextField("Age", text: $ageText)
                        .keyboardType(.numberPad)
                        .font(.metricSM)
                        .foregroundStyle(Color.textPrimary)
                        .padding(.horizontal, 14)
                        .frame(height: 52)
                        .background(Color.textPrimary.opacity(0.055))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Text("13-90 years")
                        .font(.caption)
                        .foregroundStyle(Color.mutedText)
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Average Weekly Distance")
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(String(format: "%.0f", weeklyDistanceKm))
                            .font(.metric)
                            .monospacedDigit()
                        Text("km / week")
                            .font(.bodyMD.weight(.semibold))
                            .foregroundStyle(Color.textSecondary)
                    }
                    Slider(value: $weeklyDistanceKm, in: 0...120, step: 1)
                        .tint(Color.lime)
                    Stepper("\(daysPerWeek) run days per week", value: $daysPerWeek, in: 1...7)
                        .foregroundStyle(Color.textPrimary)
                }
            }

            if weeklyDistanceRequired && weeklyDistanceKm <= 0 {
                Label("Intermediate and advanced plans need a weekly distance baseline.", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(Color.accentRecovery)
            }

            if !ageText.isEmpty && parsedAge == nil {
                Label("Enter an age between 13 and 90.", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(Color.accentRecovery)
            }

            if saved {
                Label("Training data saved.", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(Color.lime)
                    .font(.headline)
            }

            if failed {
                Text("Training data could not be saved to your CoachRunner profile. Check your connection and try again.")
                    .font(.callout)
                    .foregroundStyle(Color.red)
            }

            Button(action: saveTapped) {
                HStack {
                    if isSaving {
                        ButtonSpinner()
                    } else {
                        Label("Save Training Data", systemImage: "checkmark")
                    }
                }
            }
            .buttonStyle(NeonButtonStyle())
            .disabled(isSaving || selectedExperience.isEmpty || parsedAge == nil || (weeklyDistanceRequired && weeklyDistanceKm <= 0))

            Color.clear.frame(height: 96)
        }
        .task {
            loadInitialState()
            recentRuns = await services.recentRuns().trainingRuns
            if session.onboardingProfile.averageWeeklyDistanceKm == nil,
               let estimate = estimatedWeeklyDistance,
               weeklyDistanceKm <= 0 {
                weeklyDistanceKm = estimate
                selectedSource = estimateSource
            }
        }
    }

    private var estimatedWeeklyDistance: Double? {
        TrainingDataBaseline.averageWeeklyDistanceKm(from: recentRuns)
    }

    private var parsedAge: Int? {
        let trimmed = ageText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let age = Int(trimmed), (13...90).contains(age) else { return nil }
        return age
    }

    private var estimateSource: TrainingDataSource {
        TrainingDataBaseline.inferredSource(from: recentRuns) ?? .runSmart
    }

    private var weeklyDistanceRequired: Bool {
        let lower = selectedExperience.lowercased()
        return lower.contains("intermediate") || lower.contains("advanced") || lower.contains("competitive")
    }

    private func saveTapped() {
        Task {
            await save()
        }
    }

    private func loadInitialState() {
        let profile = session.onboardingProfile
        selectedExperience = normalizedExperience(profile.experience)
        ageText = profile.age.map(String.init) ?? ""
        weeklyDistanceKm = profile.averageWeeklyDistanceKm ?? 0
        selectedSource = profile.trainingDataSource ?? .manual
        daysPerWeek = max(1, min(7, profile.weeklyRunDays))
    }

    private func normalizedExperience(_ value: String) -> String {
        let lower = value.lowercased()
        if lower.contains("advanced") { return "Advanced" }
        if lower.contains("competitive") { return "Competitive" }
        if lower.contains("beginner") || lower.contains("base") || lower.contains("new") { return "Beginner" }
        if lower.contains("intermediate") || lower.contains("consistent") { return "Intermediate" }
        return "Intermediate"
    }

    private func experienceDetail(_ value: String) -> String {
        switch value {
        case "Beginner": "New or rebuilding"
        case "Intermediate": "Steady weekly running"
        case "Advanced": "Higher volume or workouts"
        default: "Race-focused training"
        }
    }

    private func save() async {
        var updated = session.onboardingProfile
        updated.experience = selectedExperience
        updated.age = parsedAge
        updated.averageWeeklyDistanceKm = weeklyDistanceKm > 0 ? weeklyDistanceKm : nil
        updated.trainingDataSource = updated.averageWeeklyDistanceKm == nil ? nil : selectedSource
        updated.trainingDataUpdatedAt = Date()
        updated.weeklyRunDays = daysPerWeek

        isSaving = true
        await session.completeOnboarding(updated)
        let request = TrainingGoalRequest(
            displayName: updated.displayName,
            goal: updated.goal.isEmpty ? "10K Improvement" : updated.goal,
            experience: updated.experience,
            age: updated.age,
            averageWeeklyDistanceKm: updated.averageWeeklyDistanceKm,
            trainingDataSource: updated.trainingDataSource,
            weeklyRunDays: updated.weeklyRunDays,
            preferredDays: updated.preferredDays,
            coachingTone: updated.coachingTone,
            targetDate: Calendar.current.date(byAdding: .month, value: 4, to: Date()) ?? Date()
        )
        let savedToPlan = await services.saveTrainingGoal(request)
        isSaving = false
        saved = savedToPlan
        failed = !savedToPlan

        if savedToPlan {
            RunSmartHaptics.success()
            dismiss()
        }
    }
}

private struct GoalFocusEditor: View {
    @Environment(\.runSmartServices) private var services
    @EnvironmentObject private var session: SupabaseSession
    @Environment(\.dismiss) private var dismiss

    @State private var selectedGoal: String = ""
    @State private var selectedExperience: String = ""
    @State private var selectedStyle: String = ""
    @State private var daysPerWeek: Int = 4
    @State private var isSaving = false
    @State private var saved = false
    @State private var failed = false

    private let goals = ["5K / Speed", "10K Improvement", "Half Marathon", "Marathon", "Build Habit"]
    private let experiences = ["Building Base", "Intermediate", "Advanced", "Competitive"]
    private let styles = CoachingTone.options.map(\.label)

    var body: some View {
        VStack(alignment: .leading, spacing: RunSmartSpacing.md) {
            GlassCard(glow: Color.lime) {
                VStack(alignment: .leading, spacing: 14) {
                    SectionLabel(title: "Primary Goal")
                    ForEach(goals, id: \.self) { goal in
                        Button { selectedGoal = goal } label: {
                            FlowSelectionTile(title: goal, value: "", symbol: "target", selected: selectedGoal == goal)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 14) {
                    SectionLabel(title: "Experience Level")
                    ForEach(experiences, id: \.self) { exp in
                        Button { selectedExperience = exp } label: {
                            FlowSelectionTile(title: exp, value: "", symbol: "figure.run", selected: selectedExperience == exp)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 14) {
                    SectionLabel(title: "Coaching Style")
                    if !styles.contains(selectedStyle), !selectedStyle.isEmpty {
                        Text("Saved tone is \(selectedStyle). Pick one of the three to replace it.")
                            .font(.caption)
                            .foregroundStyle(Color.mutedText)
                    }
                    ForEach(styles, id: \.self) { style in
                        Button { selectedStyle = style } label: {
                            FlowSelectionTile(title: style, value: "", symbol: "sparkles", selected: selectedStyle == style)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel(title: "Days Per Week")
                    Stepper("\(daysPerWeek) days", value: $daysPerWeek, in: 1...7)
                        .foregroundStyle(Color.textPrimary)
                }
            }

            if saved {
                Label("Goals saved!", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(Color.lime)
                    .font(.headline)
            }

            if failed {
                Text("Goal saved locally, but the web coach did not generate a plan. Try again later.")
                    .font(.callout)
                    .foregroundStyle(Color.red)
            }

            Button(action: saveTapped) {
                HStack {
                    if isSaving { ButtonSpinner() }
                    else { Label("Save Goals", systemImage: "checkmark") }
                }
            }
            .buttonStyle(NeonButtonStyle())
            .disabled(isSaving || selectedGoal.isEmpty)
        }
        .onAppear {
            selectedGoal = session.onboardingProfile.goal
            selectedExperience = session.onboardingProfile.experience
            selectedStyle = CoachingTone.displayLabel(for: session.onboardingProfile.coachingTone)
            daysPerWeek = session.onboardingProfile.weeklyRunDays
        }
    }

    private func saveTapped() {
        Task {
            await save()
        }
    }

    private func save() async {
        guard !selectedGoal.isEmpty else {
            print("[GoalFocusEditor] ❌ Cannot save: no goal selected")
            return
        }
        
        var updated = session.onboardingProfile
        updated.goal = selectedGoal
        updated.experience = selectedExperience.isEmpty ? session.onboardingProfile.experience : selectedExperience
        updated.coachingTone = selectedStyle.isEmpty ? session.onboardingProfile.coachingTone : selectedStyle
        updated.weeklyRunDays = daysPerWeek
        
        isSaving = true
        await session.completeOnboarding(updated)
        let request = TrainingGoalRequest(
            displayName: updated.displayName,
            goal: updated.goal,
            experience: updated.experience,
            age: updated.age,
            averageWeeklyDistanceKm: updated.averageWeeklyDistanceKm,
            trainingDataSource: updated.trainingDataSource,
            weeklyRunDays: updated.weeklyRunDays,
            preferredDays: updated.preferredDays,
            coachingTone: updated.coachingTone,
            targetDate: Calendar.current.date(byAdding: .month, value: 4, to: Date()) ?? Date()
        )
        let savedToPlan = await services.saveTrainingGoal(request)
        isSaving = false
        saved = savedToPlan
        failed = !savedToPlan
        
        print("[GoalFocusEditor] \(savedToPlan ? "✅" : "❌") Saved goals: \(selectedGoal), \(selectedExperience), \(selectedStyle), \(daysPerWeek) days/week")
        if savedToPlan {
            dismiss()
        }
    }
}

private struct ReminderPreferencesScaffold: View {
    @EnvironmentObject private var session: SupabaseSession
    @State private var remindersBlocked = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(alignment: .leading, spacing: RunSmartSpacing.md) {
            GlassCard(glow: Color.lime) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Reminders")
                    Toggle(isOn: Binding(
                        get: { session.onboardingProfile.notificationsEnabled },
                        set: { setReminders($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Smart return reminders")
                                .font(.bodyMD.weight(.semibold))
                            Text("Low-frequency prompts for planned runs, gentle recovery, and weekly recap.")
                                .font(.caption)
                                .foregroundStyle(Color.mutedText)
                        }
                    }
                    .tint(Color.lime)
                    if remindersBlocked {
                        ReminderProblemNotice(
                            message: "Reminders are still off. Notifications are off for CoachRunner. Turn them on in iPhone Settings, then switch this on.",
                            showsSettings: true
                        )
                    }
                    Toggle(isOn: Binding(
                        get: { session.onboardingProfile.planAdjustmentConfirmationsEnabled },
                        set: { session.setPlanAdjustmentConfirmationsEnabled($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Plan adjustment confirmations")
                                .font(.bodyMD.weight(.semibold))
                            Text("A single nudge after Flex Week confirms, summarizing tomorrow's workout.")
                                .font(.caption)
                                .foregroundStyle(Color.mutedText)
                        }
                    }
                    .tint(Color.lime)
                    PreferenceRow(title: "Workout due", value: session.onboardingProfile.notificationsEnabled ? "Morning" : "Off", symbol: "bell")
                    PreferenceRow(title: "Recovery re-plan", value: session.onboardingProfile.notificationsEnabled ? "Evening if needed" : "Off", symbol: "arrow.triangle.2.circlepath")
                    PreferenceRow(title: "Rest day reminder", value: session.onboardingProfile.notificationsEnabled ? "Late morning" : "Off", symbol: "moon")
                    PreferenceRow(title: "Weekly recap", value: session.onboardingProfile.notificationsEnabled ? "Sunday" : "Off", symbol: "calendar")
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Quiet Hours")
                    DetailLine(label: "Start", value: "9:30 PM")
                    DetailLine(label: "End", value: "6:30 AM")
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, remindersBlocked else { return }
            Task { remindersBlocked = await !PushService.shared.isAllowed() }
        }
    }

    /// Switching reminders on is the runner asking for them, so this may show the system prompt.
    private func setReminders(_ on: Bool) {
        remindersBlocked = false
        guard on else { return session.setNotificationsEnabled(false) }
        Task {
            let allowed = (try? await PushService.shared.requestAuthorization()) ?? false
            session.setNotificationsEnabled(allowed)
            remindersBlocked = !allowed
            if allowed { NotificationCenter.default.post(name: .runSmartRemindersTurnedOn, object: nil) }
        }
    }
}

private struct ConnectedServiceDetailScaffold: View {
    @State private var workoutExport = HealthKitSyncService.WorkoutExport.current
    @Environment(\.openURL) private var openURL
    @Environment(\.runSmartServices) private var services
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var session: SupabaseSession
    var serviceName: String
    private let store = RunSmartLocalStore.shared
    @State private var status: ConnectedDeviceStatus?
    @State private var isWorking = false
    @State private var recentActivities: [DBGarminActivity] = []
    @State private var garminDeviceName: String?
    @State private var healthRuns: [RecordedRun] = []
    @State private var firstSyncReview: FirstSyncReview?

    var body: some View {
        VStack(alignment: .leading, spacing: RunSmartSpacing.md) {
            GlassCard(glow: Color.lime) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Connection")
                    HStack(spacing: 12) {
                        Image(systemName: statusIcon)
                            .font(.title)
                            .foregroundStyle(statusColor)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(statusTitle)
                                .font(.title3.bold())
                            Text(statusSubtitle)
                                .foregroundStyle(Color.mutedText)
                        }
                    }
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Permissions")
                    if serviceName == "HealthKit" {
                        Text("CoachRunner uses HealthKit to read only the workout and wellness data you approve, including workouts, routes, heart rate, HRV, sleep, steps, and active energy. If you allow write access, completed GPS runs can be saved back to Health with their route, pauses, and estimated active energy.")
                            .font(.callout)
                            .foregroundStyle(Color.mutedText)
                    }
                    if serviceName == "HealthKit" {
                        Text(workoutExport.rawValue).font(.headline)
                        if workoutExport == .denied {
                            Text("In Health, tap your profile, then Apps, CoachRunner. Turn on Workouts under Allow to Write.")
                            Button("Open Health") {
                                if let health = URL(string: "x-apple-health://") {
                                    openURL(health) { opened in
                                        if !opened, let settings = URL(string: UIApplication.openSettingsURLString) {
                                            openURL(settings)
                                        }
                                    }
                                }
                            }
                        }
                        Text("Apple keeps read permission choices private. Manage each data type in Health. An empty sync can mean no data or no read access.")
                            .font(.caption)
                            .foregroundStyle(Color.mutedText)
                    } else {
                        PermissionRow(title: "Activities", enabled: permissions.contains("Activities") || permissions.contains("Workouts"))
                        PermissionRow(title: "Sleep", enabled: permissions.contains("Sleep"))
                        PermissionRow(title: "Heart rate", enabled: permissions.contains("Heart Rate") || permissions.contains("Resting HR"))
                        PermissionRow(title: "Routes", enabled: permissions.contains("Routes"))
                    }
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Controls")
                    ActionRow(title: "Connect", detail: connectActionDetail, symbol: "link") {
                        trackConnectionIntent()
                        run { await services.connect(provider: serviceName) }
                    }
                    ActionRow(title: "Sync Now", detail: syncActionDetail, symbol: "arrow.triangle.2.circlepath") {
                        run { await services.syncNow(provider: serviceName) }
                    }
                    Button("Disconnect \(serviceName)") {
                        run { await services.disconnect(provider: serviceName) }
                    }
                        .buttonStyle(NeonButtonStyle(isDestructive: true))
                        .disabled(isWorking)
                }
            }

            if let firstSyncReview, !firstSyncReview.seen {
                FirstSyncReviewCard(
                    review: firstSyncReview,
                    onNextAction: handleFirstSyncNextAction,
                    onDismiss: markFirstSyncReviewSeen
                )
            }

            if serviceName == "Garmin Connect" {
                GlassCard {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel(title: "Recent Activities")
                        if recentActivities.isEmpty {
                            Text("No activities synced yet. Tap Sync Now above once Garmin is connected.")
                                .font(.callout)
                                .foregroundStyle(Color.mutedText)
                        } else {
                            VStack(spacing: 8) {
                                ForEach(recentActivities, id: \.id) { activity in
                                    Button {
                                        router.open(.runReport(activity))
                                    } label: {
                                        RecentActivityRow(activity: activity, fallbackGarminDeviceName: garminDeviceName)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }

            if serviceName == "HealthKit" {
                GlassCard {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel(title: "Imported From Health")
                        if healthRuns.isEmpty {
                            Text("No Health workouts imported yet. Tap Sync Now after granting Health access.")
                                .font(.callout)
                                .foregroundStyle(Color.mutedText)
                        } else {
                            VStack(spacing: 8) {
                                ForEach(healthRuns.prefix(8)) { run in
                                    ActivityRow(run: run, onTap: {
                                        router.open(.postRunSummary(run))
                                    })
                                }
                            }
                        }
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            if serviceName == "HealthKit" { workoutExport = .current }
        }
        .task {
            await load()
            trackDisclosureViewedIfNeeded()
        }
    }

    private var permissions: [String] { status?.permissions ?? [] }

    private var statusTitle: String {
        if serviceName == "HealthKit", status?.state == .connected {
            return status?.lastSuccessfulSync == nil ? "Health setup requested" : "Health data imported"
        }
        return switch status?.state ?? .disconnected {
        case .connected: "Connected"
        case .connecting: "Connecting"
        case .disconnected: "Disconnected"
        case .error: "Needs attention"
        }
    }

    private var statusSubtitle: String {
        if let date = status?.lastSuccessfulSync {
            return "Last sync \(date.formatted(date: .abbreviated, time: .shortened))"
        }
        return status?.message ?? "No sync has completed yet."
    }

    private var statusIcon: String {
        switch status?.state ?? .disconnected {
        case .connected: "checkmark.circle.fill"
        case .connecting: "arrow.triangle.2.circlepath"
        case .disconnected: "link.circle"
        case .error: "exclamationmark.triangle.fill"
        }
    }

    private var statusColor: Color {
        switch status?.state ?? .disconnected {
        case .connected: Color.lime
        case .connecting: .cyan
        case .disconnected: Color.mutedText
        case .error: .orange
        }
    }

    private var connectActionDetail: String {
        if serviceName == "HealthKit" {
            return "Open the HealthKit permission sheet for approved read/write access."
        }
        return "Start the real permission or gateway flow."
    }

    private var syncActionDetail: String {
        if serviceName == "HealthKit" {
            return "Import the latest approved HealthKit workout and wellness data."
        }
        return "Pull the latest real activity data."
    }

    private func trackDisclosureViewedIfNeeded() {
        guard serviceName == "HealthKit" else { return }
        Analytics.trackHealthKitDisclosureViewed(state: status?.state.rawValue ?? "unknown")
    }

    private func trackConnectionIntent() {
        guard serviceName == "HealthKit" else { return }
        Analytics.trackHealthKitConnectTapped()
    }

    private func run(_ action: @escaping () async -> ConnectedDeviceStatus) {
        isWorking = true
        Task {
            status = await action()
            await load()
            isWorking = false
        }
    }

    private func load() async {
        let statuses = await services.deviceStatuses()
        status = statuses.first(where: { $0.provider == serviceName })
        if serviceName == "Garmin Connect" {
            garminDeviceName = status?.deviceName
        }
        if serviceName == "Garmin Connect", let userID = session.currentUserID {
            let activities = await GarminBridge.shared.recentActivities(authUserID: userID, limit: 20)
            recentActivities = Array(GarminImportProcessor.normalizedActivities(from: activities, isHidden: store.isRunHidden).prefix(10))
        }
        if serviceName == "HealthKit" {
            let runs = await services.recentRuns()
            workoutExport = .current
            healthRuns = runs.filter { $0.source == .healthKit }
        }
        firstSyncReview = await services.firstSyncReview(provider: serviceName)
    }

    private func markFirstSyncReviewSeen() {
        Task {
            await services.markFirstSyncReviewSeen(provider: serviceName)
            firstSyncReview = await services.firstSyncReview(provider: serviceName)
        }
    }

    private func handleFirstSyncNextAction() {
        guard let action = firstSyncReview?.nextAction else { return }
        Task {
            await services.markFirstSyncReviewSeen(provider: serviceName)
            await MainActor.run {
                switch action {
                case .today:
                    router.selectedTab = .today
                case .report:
                    router.selectedTab = .report
                case .plan:
                    router.selectedTab = .plan
                }
                router.activeSheet = nil
            }
        }
    }
}

private struct FirstSyncReviewCard: View {
    @Environment(\.coachAssistantActive) private var coachAssistantActive
    var review: FirstSyncReview
    var onNextAction: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        GlassCard(glow: Color.accentPrimary) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.title2)
                        .foregroundStyle(Color.accentPrimary)
                    VStack(alignment: .leading, spacing: 4) {
                        SectionLabel(title: "\(review.provider.displayName) first sync")
                        Text(review.summary)
                            .font(.callout)
                            .foregroundStyle(Color.textPrimary)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    DetailLine(label: "Imported", value: "\(review.importedCount)")
                    DetailLine(label: "Skipped", value: "\(review.skippedDuplicateCount) duplicate or hidden")
                    DetailLine(label: "Routes", value: "\(review.routeAvailabilityCount) available / \(review.routeLessCount) route-less")
                }

                Text(review.routeSummary)
                    .font(.caption)
                    .foregroundStyle(Color.textSecondary)

                if !review.recentImportedActivities.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Recent imports")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.textSecondary)
                        ForEach(review.recentImportedActivities) { activity in
                            FirstSyncActivityRow(activity: activity)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(CoachAssistantCopy.apply("Coach can now use", assistant: coachAssistantActive))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                    ForEach(review.coachCanUse, id: \.self) { item in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: "sparkle")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.accentPrimary)
                            Text(item)
                                .font(.caption)
                                .foregroundStyle(Color.textSecondary)
                        }
                    }
                }

                HStack(spacing: 10) {
                    Button(review.nextAction.title, action: onNextAction)
                        .buttonStyle(NeonButtonStyle())
                    Button("Got it", action: onDismiss)
                        .buttonStyle(.plain)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                }
            }
        }
    }
}

private struct FirstSyncActivityRow: View {
    var activity: FirstSyncActivitySummary

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: activity.hasRoute ? "map.fill" : "map")
                .font(.caption.weight(.bold))
                .foregroundStyle(activity.hasRoute ? Color.accentPrimary : Color.textTertiary)
                .frame(width: 28, height: 28)
                .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(activity.title)
                    .font(.caption.weight(.semibold))
                Text(activity.dateLabel)
                    .font(.caption2)
                    .foregroundStyle(Color.textTertiary)
            }
            Spacer()
            Text(activity.distanceLabel)
                .font(.caption.weight(.semibold))
        }
        .padding(8)
        .background(Color.textPrimary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct WorkoutStepRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var step: WorkoutStep
    var note: String
    var isLast = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if dynamicTypeSize.isAccessibilitySize {
                // Large text: title, then time and target on their own line, so neither squeezes.
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Circle()
                        .fill(step.tint)
                        .frame(width: 8, height: 8)
                        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
                        .accessibilityHidden(true)
                    Text(step.title)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("\(step.duration) · \(step.target)")
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textSecondary)
                    .padding(.leading, 20)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Circle()
                    .fill(step.tint)
                    .frame(width: 8, height: 8)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
                    .accessibilityHidden(true)
                Text(step.title)
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textPrimary)
                Spacer(minLength: 8)
                Text("\(step.duration) · \(step.target)")
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
            }
            if !note.isEmpty {
                Text(note)
                    .font(.labelLGScaled)
                    .foregroundStyle(Color.textSecondary)
                    .padding(.leading, 20)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) {
            if !isLast { Rectangle().fill(Color.border).frame(height: 1) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Board "li" row: icon, 16 semibold title, chevron, hairline below.
private struct WorkoutListRow: View {
    var title: String
    var symbol: String
    var isDestructive = false
    var showsDivider = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(isDestructive ? Color.accentHeartText : Color.accentPrimary)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.bodyLG.weight(.semibold))
                    .foregroundStyle(isDestructive ? Color.accentHeartText : Color.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 14)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                if showsDivider { Rectangle().fill(Color.border).frame(height: 1) }
            }
        }
        .buttonStyle(.plain)
    }
}

/// Board workout chip: berry tint, 14 semibold.
private struct WorkoutDetailChip: View {
    var text: String

    var body: some View {
        Text(verbatim: text)
            .font(.bodySM.weight(.semibold))
            .foregroundStyle(Color.accentPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.accentPrimary.opacity(0.12), in: Capsule())
    }
}

private struct AddRunKindTile: View {
    var kind: WorkoutKind
    var selected: Bool

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: kind.symbol)
                    .font(.title2.bold())
                    .foregroundStyle(Color.textPrimary)
            }
            .frame(height: 58)
            Text(kind.rawValue)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.72)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 116)
        .background(selected ? Color.lime.opacity(0.12) : Color.textPrimary.opacity(0.045))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(selected ? Color.lime : Color.hairline, lineWidth: selected ? 1.4 : 1))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var colors: [Color] {
        switch kind {
        case .easy: [Color.green, Color.mint]
        case .tempo: [Color.orange, Color.red]
        case .intervals: [Color.pink, Color.purple]
        case .hills: [Color.green, Color.teal]
        case .long: [Color.blue, Color.cyan]
        case .race: [Color.red, Color.pink]
        case .parkrun: [Color.teal, Color.green]
        case .strength: [Color.gray, Color.textTertiary]
        case .recovery: [Color.mint, Color.green.opacity(0.5)]
        }
    }
}

private struct RunSmartTextFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .padding(12)
            .foregroundStyle(Color.textPrimary)
            .background(Color.textPrimary.opacity(0.055))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.hairline))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct FlowTimelineStep: View {
    var index: String
    var title: String
    var detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(index)
                .font(.caption.bold())
                .foregroundStyle(Color.onAccent)
                .frame(width: 26, height: 26)
                .background(Color.lime)
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Color.mutedText)
            }
        }
    }
}

private struct FlowChip: View {
    var text: String
    var symbol: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.caption.bold())
            .foregroundStyle(Color.lime)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.lime.opacity(0.1))
            .clipShape(Capsule(style: .continuous))
    }
}

private struct DetailLine: View {
    var label: String
    var value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(Color.mutedText)
            Spacer()
            Text(value)
                .fontWeight(.semibold)
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }
}

private struct ReadinessBar: View {
    var title: String
    var value: Double
    var detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.caption.bold())
                    .foregroundStyle(Color.mutedText)
                Spacer()
                Text(detail)
                    .font(.caption.bold())
                    .foregroundStyle(Color.lime)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.textPrimary.opacity(0.08))
                    Capsule()
                        .fill(LinearGradient(colors: [Color.electricGreen, Color.lime], startPoint: .leading, endPoint: .trailing))
                        .frame(width: proxy.size.width * CGFloat(value))
                }
            }
            .frame(height: 8)
        }
    }
}

private struct PlanChangeRow: View {
    var day: String
    var before: String
    var after: String

    var body: some View {
        HStack(spacing: 12) {
            Text(day)
                .font(.caption.bold())
                .foregroundStyle(Color.onAccent)
                .frame(width: 42, height: 42)
                .background(Color.lime)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(before)
                    .font(.caption)
                    .foregroundStyle(Color.mutedText)
                Text(after)
                    .font(.headline)
            }
        }
        .padding(10)
        .background(Color.textPrimary.opacity(0.045))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct FlowSelectionTile: View {
    var title: String
    var value: String
    var symbol: String
    var selected: Bool

    var body: some View {
        HStack(spacing: 10) {
            RunSmartIconMark(size: 34, tint: .lime, selected: selected)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text(value)
                    .font(.caption)
                    .foregroundStyle(selected ? Color.lime : Color.mutedText)
            }
            Spacer()
        }
        .padding(12)
        .background(selected ? Color.lime.opacity(0.1) : Color.textPrimary.opacity(0.045))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(selected ? Color.lime : Color.hairline)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct RouteOptionRow: View {
    var title: String
    var detail: String
    var selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            RunSmartIconMark(size: 30, tint: selected ? .lime : .mutedText, selected: selected)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Color.mutedText)
            }
            Spacer()
        }
        .padding(10)
        .background(selected ? Color.lime.opacity(0.08) : Color.textPrimary.opacity(0.045))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct PreferenceRow: View {
    var title: String
    var value: String
    var symbol: String

    var body: some View {
        HStack(spacing: 12) {
            RunSmartIconMark(size: 38, tint: .lime)
            Text(title)
                .font(.headline)
            Spacer()
            Text(value)
                .font(.caption.bold())
                .foregroundStyle(Color.lime)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.lime.opacity(0.1))
                .clipShape(Capsule())
        }
        .padding(10)
        .background(Color.textPrimary.opacity(0.045))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct MetricBadge: View {
    var title: String
    var value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundStyle(Color.mutedText)
            Text(value)
                .font(.system(.title3, design: .rounded).weight(.bold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.textPrimary.opacity(0.045))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct VoicePreviewCard: View {
    var text: String

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(title: "Preview")
                HStack(spacing: 12) {
                    CoachAvatar(size: 42, showBolt: true)
                    Text(text)
                        .font(.callout)
                        .foregroundStyle(Color.textBody)
                }
            }
        }
    }
}

private struct PermissionRow: View {
    var title: String
    var enabled: Bool

    var body: some View {
        HStack {
            Text(title)
                .font(.headline)
            Spacer()
            Label(enabled ? "Enabled" : "Off", systemImage: enabled ? "checkmark.circle.fill" : "minus.circle")
                .font(.caption.bold())
                .foregroundStyle(enabled ? Color.lime : Color.mutedText)
        }
    }
}

private struct AccountScaffold: View {
    @EnvironmentObject private var session: SupabaseSession
    @EnvironmentObject private var coachLinks: CoachLinkStore
    @State private var isSigningOut = false
    @State private var showDeleteAccountConfirmation = false
    @State private var isDeletingAccount = false
    @State private var deleteAccountError: String?
    @State private var showNameSheet = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption) private var monogramSize: CGFloat = 28

    /// At accessibility sizes the rows stack, so a long or Hebrew name wraps by word and
    /// the Edit button keeps its full label (release hand test 2026-12-04).
    private var isLargeType: Bool { typeSize.isAccessibilitySize }

    private var email: String {
        session.currentEmail ?? "--"
    }

    /// Label and value side by side, or label over value at accessibility sizes.
    @ViewBuilder
    private func detailRow<Value: View>(_ label: String, @ViewBuilder value: () -> Value) -> some View {
        if isLargeType {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).foregroundStyle(Color.mutedText)
                value()
            }
        } else {
            HStack {
                Text(label).foregroundStyle(Color.mutedText)
                Spacer()
                value()
            }
        }
    }

    private var memberSince: String {
        guard let createdAt = session.currentMemberSince else { return "--" }
        let fmt = DateFormatter()
        fmt.dateStyle = .medium
        return fmt.string(from: createdAt)
    }

    private var isDemoMode: Bool {
        RunSmartDemoMode.isEnabled
    }

    var body: some View {
        VStack(alignment: .leading, spacing: RunSmartSpacing.md) {
            if RunSmartFeatures.coachModeEnabled, let notice = coachLinks.leaveNotice {
                Text(notice)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityLabel(notice)
                    .onAppear {
                        Task {
                            try? await Task.sleep(for: .seconds(4))
                            if coachLinks.leaveNotice == notice {
                                coachLinks.leaveNotice = nil
                            }
                        }
                    }
            }

            if RunSmartFeatures.coachModeEnabled, let link = coachLinks.currentLink {
                NavigationLink(value: SecondaryDestination.myCoach) {
                    HStack {
                        Text(LeaveCoachCopy.monogram(for: link.coachName))
                            .font(.caption.weight(.bold))
                            .frame(width: monogramSize, height: monogramSize)
                            .background(Color.textPrimary.opacity(0.08), in: Circle())
                        Text("My coach")
                            .font(.body.weight(.semibold))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.mutedText)
                    }
                    .foregroundStyle(Color.textPrimary)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("My coach")
            } else if RunSmartFeatures.coachModeEnabled && coachLinks.showsJoinCoach {
                NavigationLink(value: SecondaryDestination.joinCoach) {
                    HStack {
                        Label("Join a coach", systemImage: "person.2.fill")
                            .font(.body.weight(.semibold))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.mutedText)
                    }
                    .foregroundStyle(Color.textPrimary)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Join a coach")
            }

            if isDemoMode {
                GlassCard(glow: Color.accentAmber) {
                    Label(
                        "Demo Mode is local only. No Apple, Supabase, Garmin, HealthKit, analytics, or account deletion calls are made.",
                        systemImage: "video.badge.checkmark"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }

            GlassCard(glow: Color.lime) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Signed In")
                    let signedInLayout = isLargeType
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                        : AnyLayout(HStackLayout(spacing: 14))
                    signedInLayout {
                        if !isLargeType {
                            Image(systemName: "person.crop.circle.fill")
                                .font(.system(size: 38))
                                .foregroundStyle(Color.lime)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(RunnerName.resolved(session.displayName) ?? "Add your name")
                                .font(.headline)
                                .foregroundStyle(RunnerName.resolved(session.displayName) == nil ? Color.mutedText : Color.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(email)
                                .font(.caption)
                                .foregroundStyle(Color.mutedText)
                                .lineLimit(isLargeType ? 2 : 1)
                                .truncationMode(.middle)
                        }
                        if !isLargeType { Spacer(minLength: 8) }
                        Button(RunnerName.resolved(session.displayName) == nil ? "Add" : "Edit") {
                            showNameSheet = true
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Edit your name")
                        .accessibilityIdentifier("settings.editName")
                    }
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Account Details")
                    detailRow("Email") {
                        Text(email).font(.subheadline).lineLimit(isLargeType ? 2 : 1).truncationMode(.middle)
                    }
                    detailRow("Member since") {
                        Text(memberSince).font(.subheadline)
                    }
                    detailRow("Auth provider") {
                        Label("Apple", systemImage: "apple.logo").font(.subheadline)
                    }
                }
            }

            Button {
                isSigningOut = true
                Task {
                    await session.signOut()
                    isSigningOut = false
                }
            } label: {
                if isSigningOut {
                    ProgressView().tint(Color.accentHeartText)
                } else {
                    Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                }
            }
            .buttonStyle(NeonButtonStyle(isDestructive: true))
            .disabled(isSigningOut || isDemoMode)

            Text(isDemoMode ? "Sign out is disabled while recording Demo Mode." : "Signing out returns you to the sign-in screen, where you can register a new account or switch users.")
                .font(.caption)
                .foregroundStyle(Color.mutedText)
                .padding(.horizontal, 4)

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Delete Account")
                    Text("Permanently delete your account, training plans, run history, and all personal data from CoachRunner. This cannot be undone.")
                        .font(.caption)
                        .foregroundStyle(Color.mutedText)

                    // Delete Account
                    Button(role: .destructive) {
                        showDeleteAccountConfirmation = true
                    } label: {
                        if isDeletingAccount {
                            ProgressView().tint(Color.accentHeartText)
                        } else {
                            Label("Delete Account", systemImage: "person.crop.circle.badge.minus")
                        }
                    }
                    .buttonStyle(NeonButtonStyle(isDestructive: true))
                    .disabled(isDeletingAccount || isSigningOut || isDemoMode)
                }
            }
        }
        .sheet(isPresented: $showNameSheet) {
            RunnerNameSheet(currentName: session.displayName)
        }
        .confirmationDialog(
            "Delete your CoachRunner account?",
            isPresented: $showDeleteAccountConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete Account", role: .destructive) {
                Task { await deleteAccount() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes your account, training plans, and run history. This cannot be undone.")
        }
        .alert("Could not delete account", isPresented: Binding(
            get: { deleteAccountError != nil },
            set: { if !$0 { deleteAccountError = nil } }
        )) {
            Button("OK", role: .cancel) { deleteAccountError = nil }
        } message: {
            Text(deleteAccountError ?? "Please try again.")
        }
    }

    private func deleteAccount() async {
        isDeletingAccount = true
        do {
            try await session.deleteAccount()
            // Success: session is cleared and the app returns to sign-in.
        } catch {
            deleteAccountError = error.localizedDescription
        }
        isDeletingAccount = false
    }
}
